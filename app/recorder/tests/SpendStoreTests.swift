import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The store's fourth migration: what Claude Code work cost, and each agent that finished. Dollars are only
/// ever added, and an agent's row only ever grows, so two writes in either order leave the same rows.
/// Version 1.4.0 still opens a store that holds the tables, and a store opened to read only is not
/// migrated. Each expected value is worked by hand, from amounts that a double holds exactly.
@Suite("The store and what Claude Code work cost")
struct SpendStoreTests {
    /// 29,400,000 whole minutes since 1970.
    let t = Date(timeIntervalSince1970: 1_764_000_000)
    let minute: Int64 = 29_400_000
    /// 1,764,499,990 s is 29,408,333.17 minutes, and the nearest minute is 29,408,333, which is 1,764,499,980 s.
    let week = ResetTime(Date(timeIntervalSince1970: 1_764_499_990))
    let weekSeconds: Int64 = 1_764_499_980

    struct SpendRow: Equatable { var minute: Int64, week: Int64, model: String, usd: Double }
    struct RunRow: Equatable { var agent: String, model: String, effort: String?, startedAt: Double, endedAt: Double, usd: Double }

    func spend(_ recorder: Recorder) async throws -> [SpendRow] {
        try await recorder.db.read { db in
            try GRDB.Row.fetchAll(db, sql: "SELECT * FROM spend ORDER BY minute, week, model").map {
                SpendRow(minute: $0["minute"], week: $0["week"], model: $0["model"], usd: $0["usd"])
            }
        }
    }

    func runs(_ recorder: Recorder) async throws -> [RunRow] {
        try await recorder.db.read { db in
            try GRDB.Row.fetchAll(db, sql: "SELECT * FROM agentRun ORDER BY agent").map {
                RunRow(agent: $0["agent"], model: $0["model"], effort: $0["effort"], startedAt: $0["startedAt"], endedAt: $0["endedAt"], usd: $0["usd"])
            }
        }
    }

    func fresh() throws -> Recorder { try Recorder(file: try LegacyFolder().store) }

    func run(_ agent: String, effort: String?, end: TimeInterval, usd: Double, model: String = "claude-opus-5-5") -> AgentRun {
        AgentRun(agent: agent, model: model, effort: effort, startedAt: t, endedAt: t + end, dollars: usd)
    }

    @Test("Two posts of one minute, week and model add up, in either order, and another minute has its own row")
    func addsUp() async throws {
        let first = Spent(at: t + 5, week: week, dollars: ["claude-opus-5-5": 0.5, "claude-sonnet-5-5": 0.25], finished: [])
        let second = Spent(at: t + 50, week: week, dollars: ["claude-opus-5-5": 0.125], finished: [])
        let later = Spent(at: t + 60, week: week, dollars: ["claude-opus-5-5": 1], finished: [])
        let expected = [
            SpendRow(minute: minute, week: weekSeconds, model: "claude-opus-5-5", usd: 0.625),
            SpendRow(minute: minute, week: weekSeconds, model: "claude-sonnet-5-5", usd: 0.25),
            SpendRow(minute: minute + 1, week: weekSeconds, model: "claude-opus-5-5", usd: 1),
        ]
        let forward = try fresh(), backward = try fresh()
        for spent in [first, second, later] { try await forward.add(spent) }
        for spent in [later, second, first] { try await backward.add(spent) }
        #expect(try await spend(forward) == expected)
        #expect(try await spend(backward) == expected)
    }

    @Test("A part below zero is kept and added as it is")
    func belowZero() async throws {
        let recorder = try fresh()
        try await recorder.add(Spent(at: t, week: week, dollars: ["claude-opus-5-5": -0.25], finished: []))
        #expect(try await spend(recorder) == [SpendRow(minute: minute, week: weekSeconds, model: "claude-opus-5-5", usd: -0.25)])
        try await recorder.add(Spent(at: t + 1, week: week, dollars: ["claude-opus-5-5": 1], finished: []))
        #expect(try await spend(recorder) == [SpendRow(minute: minute, week: weekSeconds, model: "claude-opus-5-5", usd: 0.75)])
    }

    @Test("A post with no week keeps its finished agents and no dollars")
    func noWeek() async throws {
        let recorder = try fresh()
        try await recorder.add(Spent(at: t, week: nil, dollars: ["claude-opus-5-5": 3], finished: [run("a1", effort: "high", end: 600, usd: 2)]))
        #expect(try await spend(recorder) == [])
        #expect(try await runs(recorder) == [RunRow(agent: "a1", model: "claude-opus-5-5", effort: "high", startedAt: 1_764_000_000, endedAt: 1_764_000_600, usd: 2)])
    }

    @Test("An agent that finishes twice keeps the run that ended first, whole, in either order")
    func finishesTwice() async throws {
        // Resumed and finished again: later and dearer, with the wait between its runs in its span. Then a `/clear` read
        // its cost from zero: later and cheaper. The same end said again with a larger cost keeps the larger.
        let first = run("a1", effort: "high", end: 100, usd: 1.5)
        let dearer = run("a1", effort: "low", end: 300, usd: 2.5)
        let cheaper = run("a1", effort: "low", end: 500, usd: 0.5)
        let again = run("a1", effort: "high", end: 100, usd: 1.75)
        let other = run("a2", effort: nil, end: 50, usd: 0.25, model: "claude-sonnet-5-5")
        let start = 1_764_000_000.0
        for order in [[first, dearer, cheaper], [cheaper, dearer, first], [dearer, first, cheaper]] {
            let recorder = try fresh()
            for one in order { try await recorder.add(Spent(at: t, week: week, dollars: [:], finished: [one, other])) }
            #expect(try await runs(recorder) == [
                RunRow(agent: "a1", model: "claude-opus-5-5", effort: "high", startedAt: start, endedAt: start + 100, usd: 1.5),
                RunRow(agent: "a2", model: "claude-sonnet-5-5", effort: nil, startedAt: start, endedAt: start + 50, usd: 0.25),
            ])
        }
        for order in [[first, again], [again, first]] {
            let recorder = try fresh()
            for one in order { try await recorder.add(Spent(at: t, week: week, dollars: [:], finished: [one])) }
            #expect(try await runs(recorder).map(\.usd) == [1.75])
        }
    }

    @Test("A post with nothing in it writes nothing, and one the table refuses keeps nothing of itself")
    func nothing() async throws {
        let recorder = try fresh()
        try await recorder.add(Spent(at: t, week: week, dollars: [:], finished: []))
        await #expect(throws: (any Error).self) {
            try await recorder.add(Spent(at: t, week: week, dollars: ["claude-opus-5-5": 1], finished: [run("a1", effort: nil, end: 10, usd: 0)]))
        }
        #expect(try await spend(recorder) == [])
        #expect(try await runs(recorder) == [])
    }

    @Test("Version 1.4.0 opens a store with the fourth migration, rewrites its accounts, and the rows are still there")
    func goingBack() async throws {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        try await recorder.add(Spent(at: t, week: week, dollars: ["claude-opus-5-5": 0.5], finished: [run("a1", effort: "high", end: 100, usd: 1.5)]))
        try recorder.close()

        // 1.4.0's migrator registers the first migration alone, and its catalog writes the account table whole.
        let old = {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("1") { _ in Issue.record("1.4.0 ran the first migration again") }
            return migrator
        }()
        let pool = try DatabasePool(path: file.path)
        try old.migrate(pool)
        try await pool.write { db in
            #expect(try old.hasCompletedMigrations(db))
            try db.execute(sql: """
                DELETE FROM account;
                INSERT INTO account (id, provider, name, position, status) VALUES ('00000000-0000-4000-8000-00000000000A', 'anthropic', 'Office', 0, 'connected');
                UPDATE store SET heldAccounts = 1;
                """)
        }
        try pool.close()

        let back = try Recorder(file: file)
        #expect(try await spend(back) == [SpendRow(minute: minute, week: weekSeconds, model: "claude-opus-5-5", usd: 0.5)])
        #expect(try await runs(back) == [RunRow(agent: "a1", model: "claude-opus-5-5", effort: "high", startedAt: 1_764_000_000, endedAt: 1_764_000_100, usd: 1.5)])
        try await back.add(Spent(at: t, week: week, dollars: ["claude-opus-5-5": 0.25], finished: []))
        #expect(try await spend(back).map(\.usd) == [0.75])
        try back.close()
    }

    @Test("A store at the third migration opened to read only is not migrated")
    func readingOnlyIsNotMigrated() async throws {
        let file = try LegacyFolder().store
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool, upTo: "3")
        try pool.close()

        let reader = try Recorder(readingOnly: file)
        try reader.close()
        let check = try DatabasePool(path: file.path)
        #expect(try await check.read { try Recorder.schema.appliedMigrations($0) } == ["1", "2", "3"])
        #expect(try await check.read { try $0.tableExists("spend") } == false)
        try check.close()
    }
}
