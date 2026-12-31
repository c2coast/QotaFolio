import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The store's seventh migration, the table `estimate`, and what each write may do to a row. Times are seconds from 1,764,000,000 s since 1970, and every row
/// is written out by hand: one builder of a type, said at 0.8 units, that took one.
@Suite("The store and the estimates")
struct EstimateStoreTests {
    let t = Date(timeIntervalSince1970: 1_764_000_000)

    static let said = #"{"high":3.2,"level":1,"lines":[{"family":"opus","highest":1,"isKnown":true,"kind":"subagent","likely":{"opus":0.8},"lowest":1,"type":"reviewer","who":"agents"}],"low":0.3,"v":1}"#
    static let took = #"{"endedAt":1764000300,"inNoPart":{"took":{"opus":2},"who":[{"agents":1,"family":"opus","kind":"subagent","type":"a"},{"agents":2,"family":"opus","kind":"subagent","type":"b"}]},"lines":[{"each":[1],"place":0,"ran":1,"took":{"opus":1}}],"v":1}"#

    static func put(_ db: Database, at: Double, loop: String? = "c1", said: String = said, overAt: Double? = nil, took: String? = nil) throws {
        try db.execute(sql: "INSERT INTO estimate (at, loop, said, overAt, took) VALUES (?, ?, ?, ?, ?)", arguments: [1_764_000_000 + at, loop, said, overAt.map { 1_764_000_000 + $0 }, took])
    }

    /// Each row as text, in the order of its number.
    static func rows(_ recorder: Recorder) async throws -> [String] {
        try await recorder.db.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM estimate ORDER BY number").map { row in
                ["number", "at", "loop", "said", "overAt", "took"].map { (row[$0] as DatabaseValue).description }.joined(separator: " | ")
            }
        }
    }

    func post(at: TimeInterval) -> Spent {
        let run = Run(turn: "t\(at)", agent: "a1", conversation: "c9", parent: "c9", kind: .subagent, type: nil, workflow: nil, background: true, opened: .launch, whole: true,
                      model: "claude-opus-5-6", effort: nil, startedAt: t + at - 1, endedAt: t + at, outcome: .answer, requests: 1, first: 1, last: 1,
                      tokens: Run.Tokens(input: 1, written5m: 0, written1h: 0, read: 0, output: 1), answerChars: nil, parentAtStart: nil, parentAtEnd: nil, briefChars: nil)
        return Spent(at: t + at, week: nil, dollars: [:], finished: [], runs: [run])
    }

    // MARK: - What a write does

    @Test("Each new estimate gets the next number, and one that was deleted never gives its number to another")
    func numbers() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let kept = try #require(KeptEstimate.read(Self.said, at: t))
        #expect(try await recorder.write(.init(new: [("c1", kept), ("c1", kept)])) == [1, 2])
        try await recorder.db.write { try $0.execute(sql: "DELETE FROM estimate") }
        #expect(try await recorder.write(.init(new: [("c2", kept)])) == [3])
        #expect(try await Self.rows(recorder) == ["3 | 1764000000.0 | \"c2\" | \(DatabaseValue(value: Self.said)!) | NULL | NULL"])
        let row = try #require(try await recorder.db.read { try Recorder.openEstimates($0) }.first)
        #expect(row.number == 3 && row.loop == "c2" && row.said == kept)
        #expect(try await recorder.db.read { try Recorder.estimate(4, $0) } == .none)
    }

    /// The first word is at 60. A second at 90 changes nothing, and nil takes it back.
    @Test("The first word stands until it is taken back, and a settled row hears none")
    func word() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        try await recorder.db.write { db in
            try Self.put(db, at: 0)
            try Self.put(db, at: 0, loop: nil, took: Self.took)
        }
        func overAt() async throws -> [Double?] { try await recorder.db.read { try Double?.fetchAll($0, sql: "SELECT overAt - 1764000000 FROM estimate ORDER BY number") } }
        for (at, stands) in [(60.0, 60.0), (90, 60), (nil, nil), (90, 90)] as [(Double?, Double?)] {
            _ = try await recorder.write(.init(word: (1, at.map { t + $0 })))
            _ = try await recorder.write(.init(word: (2, at.map { t + $0 })))
            #expect(try await overAt() == [stands, nil])
        }
    }

    /// A request read row 1 before another took the word on it. What it worked out without the word is not written over what the other did.
    @Test("What was worked out under another word is not written, and a settled row is written to no more")
    func stale() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        try await recorder.db.write { try Self.put($0, at: 0) }
        let before = try #require(try await recorder.db.read { try Recorder.openEstimates($0) }.first)
        let late = try #require(EstimateRow(number: 1, at: t, loop: "c1", said: Self.said, overAt: nil, took: Self.took))
        _ = try await recorder.write(.init(word: (1, t + 60)))
        _ = try await recorder.write(.init(rows: [late, late.settled()]))
        #expect(try await recorder.db.read { try Recorder.openEstimates($0) }.first?.took == nil)

        let said = try #require(EstimateRow(number: 1, at: t, loop: "c1", said: Self.said, overAt: t + 60, took: Self.took))
        _ = try await recorder.write(.init(rows: [said.settled()]))
        let settled = try await Self.rows(recorder)
        #expect(settled[0].contains("| NULL | ") && !settled[0].contains("type"))
        _ = try await recorder.write(.init(word: (1, nil), rows: [said, before]))
        #expect(try await Self.rows(recorder) == settled)
    }

    /// Thirty days are 2,592,000 s, and the post is at 2,592,100. Rows 1 and 2 were made a second before its limit of 100 and row 3 at it. Row 1 has what it took and is settled:
    /// its two entries of no part differ by their type alone, and are one of three. Row 2 has none and goes, and so does row 4, which was settled when nothing had been launched for it.
    /// Row 5 was settled with what it took and stays as it is. Rows 6 and 7 are of a later version, by one text or the other, and stay whole.
    @Test("A post's write alone settles or deletes what is thirty days old, and leaves a row of a later version whole")
    func thirtyDays() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let later = Self.said.replacingOccurrences(of: "\"v\":1", with: "\"v\":2"), tookLater = Self.took.replacingOccurrences(of: "\"v\":1", with: "\"v\":2")
        try await recorder.db.write { db in
            try Self.put(db, at: 99, overAt: 200, took: Self.took)
            try Self.put(db, at: 99)
            try Self.put(db, at: 100, took: Self.took)
            try Self.put(db, at: 0, loop: nil)
            try Self.put(db, at: 0, loop: nil, took: Self.took)
            try Self.put(db, at: 0, said: later)
            try Self.put(db, at: 0, took: tookLater)
        }
        let before = try await Self.rows(recorder)
        try await recorder.add(Spent(at: t + 2_592_100, week: nil, dollars: [:], finished: [], runs: []))
        #expect(try await Self.rows(recorder) == before)
        try await recorder.add(post(at: 2_592_100))
        let after = try await Self.rows(recorder)
        #expect(Array(after.dropFirst()) == [before[2], before[4], before[5], before[6]])
        let settled = Self.took.replacingOccurrences(of: #"[{"agents":1,"family":"opus","kind":"subagent","type":"a"},{"agents":2,"family":"opus","kind":"subagent","type":"b"}]"#,
                                                     with: #"[{"agents":3,"family":"opus","kind":"subagent"}]"#)
        #expect(after[0] == "1 | 1764000099.0 | NULL | \(DatabaseValue(value: Self.said.replacingOccurrences(of: #""type":"reviewer","#, with: ""))!) | 1764000200.0 | \(DatabaseValue(value: settled)!)")
    }

    /// Of 1 to 4 the second was never said to be over, and the third was, while an agent of it still ran. Row 5 is of a later version.
    @Test("The next estimates learn from the latest rows that hold what they need, and a row of a later version is passed over")
    func taught() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let held = Self.took.replacingOccurrences(of: #""inNoPart""#, with: #""held":{"said":0.8,"took":3},"inNoPart""#)
        try await recorder.db.write { db in
            try Self.put(db, at: 0, loop: nil, overAt: 60, took: held)
            try Self.put(db, at: 0, took: Self.took)
            try Self.put(db, at: 0, overAt: 60, took: Self.took)
            try Self.put(db, at: 0, overAt: 60, took: held)
            try Self.put(db, at: 0, said: Self.said.replacingOccurrences(of: "\"v\":1", with: "\"v\":2"), overAt: 60, took: held)
        }
        #expect(try await recorder.db.read { try Recorder.taughtEstimates(100, $0) }.map(\.number) == [4, 1])
        #expect(try await recorder.db.read { try Recorder.taughtEstimates(1, $0) }.map(\.number) == [4])
        #expect(try await recorder.db.read { try Recorder.openEstimates($0) }.map(\.number) == [2, 3, 4])
        #expect(try await recorder.db.read { try Recorder.estimate(5, $0) } == .some(nil))
    }

    /// SQLite takes a partial index only where a read says the index's condition in its own words, and else reads the whole table without a word. A settled row is there for good.
    @Test("The two reads of unsettled rows find them by their index and never read the whole table")
    func plans() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let run = try await recorder.db.write { db in
            var run: [String] = []
            db.trace { event in
                if case .statement(let statement) = event { run.append(statement.expandedSQL) }
            }
            defer { db.trace(options: [], nil) }
            _ = try Recorder.openEstimates(db)
            try Recorder.settleEstimates(at: t, db)
            return run.filter { $0.hasPrefix("SELECT * FROM estimate ") }
        }
        #expect(run.count == 2)
        for sql in run {
            let plan = try await recorder.db.read { try Row.fetchAll($0, sql: "EXPLAIN QUERY PLAN \(sql)").map { $0["detail"] as String } }
            #expect(plan.first?.contains("USING INDEX estimateUnsettled") == true, "\(sql)\n\(plan.joined(separator: "\n"))")
        }
    }

    // MARK: - A request, from the store to the store

    static let layout = #"{"layout": {"name": "one job", "lines": [{"id": "builder", "does": "builds it", "agents": {"model": "opus", "effort": "high", "count": {"counted": 1}}}]}}"#

    /// A new store holds no account, so the text says so, and the estimate is kept all the same: work is held in units and not in percent of an account.
    @Test("A request is answered from the store and kept in it, and one whose write fails is answered without a number")
    func request() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store), failures = Failures(), words = TimeWords(timeZone: .gmt, now: t)
        let ask = try EstimateAsk(json: Data(Self.layout.utf8)), asker = AskingLoop(loop: "c1", session: nil, week: .unknown)
        func answer(_ ask: EstimateAsk) async -> EstimateAnswer { await recorder.answer(ask, from: asker, hiding: [], words) { failures.add($0) } }
        guard case .said(let text) = await answer(ask) else { Issue.record("not answered"); return }
        #expect(text.contains("No Claude account to show") && text.contains("\nThis is estimate 1. "))
        #expect(try await recorder.db.read { try Recorder.openEstimates($0) }.map(\.loop) == ["c1"])
        #expect(await answer(try EstimateAsk(json: Data(#"{"number": 7}"#.utf8))) == .refused("No estimate 7 is kept. One that nobody acted on goes after thirty days."))
        #expect(failures.count == 0)

        // Nothing more can be written, as on a full disk, and everything still reads.
        try await recorder.db.write { try $0.execute(sql: "CREATE TRIGGER full BEFORE INSERT ON estimate BEGIN SELECT RAISE(FAIL, 'full'); END") }
        guard case .said(let unkept) = await answer(ask) else { Issue.record("not answered"); return }
        #expect(unkept.hasSuffix("\nIt could not be kept, so it has no number.") && failures.count == 1)
        try recorder.close()
        #expect(await answer(ask) == .failed("QotaFolio's record could not be read, so nothing can be estimated.") && failures.count == 2)
    }

    /// How many failures the store was told of.
    final class Failures: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [any Error] = []
        var count: Int { lock.withLock { all.count } }
        func add(_ error: any Error) { lock.withLock { all.append(error) } }
    }

    // MARK: - The migration

    /// A store at the sixth migration with a row in each table that a read answers from.
    func sixth() async throws -> (file: URL, contents: [String: [String]]) {
        let (file, _) = try await RunStoreTests().fifth()
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool, upTo: "6")
        let contents = try await pool.write { db in
            try db.execute(sql: """
                INSERT INTO run (turn, agent, conversation, kind, whole, model, startedAt, endedAt, requests, first, last, input, written5m, written1h, read, output)
                VALUES ('t1', 'a1', 'c1', 'subagent', 1, 'claude-opus-5-6', 1, 2, 1, 1, 1, 1, 0, 0, 0, 1)
                """)
            return try RunStoreTests.contents(db)
        }
        try pool.close()
        return (file, contents)
    }

    @Test("A store at the sixth migration opens at the seventh while another program reads it, with every earlier table as it was")
    func sixthToSeventh() async throws {
        let (file, before) = try await sixth()
        var configuration = Configuration()
        configuration.allowsUnsafeTransactions = true
        let reader = try DatabaseQueue(path: file.path, configuration: configuration)
        try await reader.writeWithoutTransaction { db in
            try db.execute(sql: "BEGIN")
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM run") == 1)
        }
        // This build, opening the store to read only, reads the table as empty.
        let earlier = try Recorder(readingOnly: file)
        #expect(try await earlier.db.read { try Recorder.openEstimates($0).count + Recorder.taughtEstimates(1, $0).count } == 0)
        #expect(try await earlier.db.read { try Recorder.estimate(1, $0) } == .none)
        try earlier.close()

        let version = try await reader.writeWithoutTransaction { try Int.fetchOne($0, sql: "PRAGMA user_version") }
        let recorder = try Recorder(file: file)
        #expect(try await recorder.db.read { try Recorder.schema.appliedMigrations($0) } == ["1", "2", "3", "4", "5", "6", "7"])
        #expect(try await recorder.db.read { try Int.fetchOne($0, sql: "PRAGMA user_version") } == version)
        var after = try await recorder.db.read(RunStoreTests.contents)
        #expect(after.removeValue(forKey: "estimate") != nil && after.removeValue(forKey: "estimateUnsettled") != nil && after.removeValue(forKey: "sqlite_sequence") != nil)
        #expect(after == before && before.count > 12)
        #expect(try await recorder.db.read { try $0.columns(in: "estimate").map { "\($0.name) \($0.type)\($0.isNotNull ? " NOT NULL" : "")" } }
            == ["number INTEGER", "at REAL NOT NULL", "loop TEXT", "said TEXT NOT NULL", "overAt REAL", "took TEXT"])
        try await reader.writeWithoutTransaction { try $0.execute(sql: "COMMIT") }
        try reader.close()
        try recorder.close()
    }

    /// A table of that name stands already, so the migration's first statement fails.
    @Test("A seventh migration that fails leaves the store as it was")
    func fails() async throws {
        let (file, _) = try await sixth()
        let pool = try DatabasePool(path: file.path)
        let before = try await pool.write { db in
            try db.execute(sql: "CREATE TABLE estimate (mine TEXT)")
            return try RunStoreTests.contents(db)
        }
        #expect(throws: DatabaseError.self) { try Recorder.schema.migrate(pool) }
        #expect(try await pool.read(RunStoreTests.contents) == before)
        #expect(try await pool.read { try Recorder.schema.appliedMigrations($0) } == ["1", "2", "3", "4", "5", "6"])
        try pool.close()
    }

    @Test("Version 1.4.0, which knows no table estimate, opens a store that holds one, and the row is still there when this one is back")
    func goingBack() async throws {
        let file = try LegacyFolder().store, recorder = try Recorder(file: file)
        try await recorder.db.write { try Self.put($0, at: 0, took: Self.took) }
        let before = try await Self.rows(recorder)
        try recorder.close()
        let pool = try DatabasePool(path: file.path)
        try AddressTests.old.migrate(pool)
        try await pool.write { try $0.execute(sql: "DELETE FROM account; UPDATE store SET heldAccounts = 1") }
        try pool.close()
        let back = try Recorder(file: file)
        #expect(try await Self.rows(back) == before && before.count == 1)
        try back.close()
    }
}

private extension KeptEstimate {
    static func read(_ said: String, at: Date) -> KeptEstimate? { EstimateRow(number: 1, at: at, loop: "c1", said: said, overAt: nil, took: nil)?.said }
}
