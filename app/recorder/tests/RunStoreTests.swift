import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The store's sixth migration, the table `run`, the seventh, its three later columns, and the rule that gives each turn one row. Times are seconds from
/// 1,764,000,000 s since 1970. Every row is written out by hand.
@Suite("The store and the run of each turn")
struct RunStoreTests {
    let t = Date(timeIntervalSince1970: 1_764_000_000)

    func fresh() throws -> Recorder { try Recorder(file: try LegacyFolder().store) }

    func run(_ turn: String, whole: Bool = true, from start: TimeInterval = 0, to end: TimeInterval, outcome: Run.Outcome? = nil, requests: Int, output: Int = 100,
             parent: String? = "c1", type: String? = nil, answerChars: Int? = nil, parentAtStart: Int? = nil, briefChars: Int? = nil, steps: Int? = nil,
             firstRead: Int? = nil, lastOutput: Int? = nil) -> Run {
        Run(turn: turn, agent: "a1", conversation: "c1", parent: parent, kind: .workflow, type: type, workflow: "wf1", background: true, opened: .launch,
            whole: whole, model: "claude-opus-5-6", effort: nil, startedAt: t + start, endedAt: t + end, outcome: outcome, requests: requests, first: 9_000,
            last: 10_000, tokens: Run.Tokens(input: 1, written5m: 2, written1h: 3, read: 4, output: output), steps: steps,
            firstRead: firstRead, lastOutput: lastOutput, answerChars: answerChars, parentAtStart: parentAtStart, parentAtEnd: nil, briefChars: briefChars)
    }

    func spent(_ runs: [Run], at: TimeInterval = 100) -> Spent { Spent(at: t + at, week: nil, dollars: [:], finished: [], runs: runs) }

    /// The old copy of the mod heard the turn from its start, with its brief: at one request, and at three. The new one was
    /// loaded in the middle: it heard two requests, the lead it belongs to, and the end. The later entry is the one of three
    /// requests, whole, with its start and its count of the lead's requests. The end's outcome is not a part of it. The
    /// brief's length, the type and the report's length come from the others.
    @Test("The entries of one turn that two copies of the mod heard leave the same row in every order")
    func anyOrder() async throws {
        let early = run("t1", to: 10, requests: 1, parent: nil, type: "Explore", parentAtStart: 31, briefChars: 5_200)
        let late = run("t1", to: 40, requests: 3, output: 300, parent: nil, parentAtStart: 31)
        let other = run("t1", whole: false, from: 20, to: 50, outcome: .answer, requests: 2, answerChars: 900, parentAtStart: 9)
        let row = run("t1", to: 40, requests: 3, output: 300, type: "Explore", answerChars: 900, parentAtStart: 31, briefChars: 5_200)
        for order in [[early, late, other], [early, other, late], [late, early, other], [late, other, early], [other, early, late], [other, late, early]] {
            let recorder = try fresh()
            for one in order { try await recorder.add(spent([one])) }
            #expect(try await recorder.runs(since: t) == [row])
        }
    }

    /// The copy that heard the launch said one request. The one loaded after it heard three and the end, and no launch, so it
    /// knows neither the workflow nor what woke the turn.
    @Test("What only the launch says of a turn stays, when the later entry is from a copy that did not hear it")
    func namedByItsLaunch() async throws {
        let launch = run("t1", to: 10, requests: 1, type: "Explore", parentAtStart: 31, briefChars: 5_200)
        var rest = run("t1", whole: false, from: 20, to: 50, outcome: .answer, requests: 3, parent: nil, answerChars: 900)
        (rest.workflow, rest.background, rest.opened) = (nil, nil, nil)
        var row = rest
        (row.workflow, row.background, row.opened, row.parent, row.type, row.briefChars) = ("wf1", true, .launch, "c1", "Explore", 5_200)
        for order in [[launch, rest], [rest, launch]] {
            let recorder = try fresh()
            for one in order { try await recorder.add(spent([one])) }
            #expect(try await recorder.runs(since: t) == [row])
        }
    }

    /// At equal requests the entry with an outcome is later, then the one that ended later, then the one of more output.
    @Test("Of two entries with as many requests the later is the one that ended, then the one heard last, then the one of more output", arguments: [
        ((50.0, nil, 100), (40.0, Run.Outcome.answer, 100)), ((40, .answer, 200), (50, .answer, 100)), ((40, .answer, 100), (40, .answer, 200)),
    ] as [((TimeInterval, Run.Outcome?, Int), (TimeInterval, Run.Outcome?, Int))])
    func later(earlier: (TimeInterval, Run.Outcome?, Int), later: (TimeInterval, Run.Outcome?, Int)) async throws {
        let (a, b) = (run("t1", to: earlier.0, outcome: earlier.1, requests: 2, output: earlier.2), run("t1", to: later.0, outcome: later.1, requests: 2, output: later.2))
        for order in [[a, b], [b, a]] {
            let recorder = try fresh()
            for one in order { try await recorder.add(spent([one])) }
            #expect(try await recorder.runs(since: t) == [b])
        }
    }

    /// A request's tokens are said before its tool calls are known, and a post can go between. So the second entry differs by its steps alone.
    @Test("The steps that come a moment after a request's tokens reach the row, in every order")
    func stepsAfterTokens() async throws {
        let without = run("t1", to: 40, requests: 2, firstRead: 700, lastOutput: 60), none = run("t1", to: 40, requests: 2, steps: 0, firstRead: 700, lastOutput: 60)
        let row = run("t1", to: 40, requests: 2, steps: 3, firstRead: 700, lastOutput: 60)
        for order in [[without, none, row], [row, none, without], [none, row, without]] {
            let recorder = try fresh()
            for one in order { try await recorder.add(spent([one])) }
            #expect(try await recorder.runs(since: t) == [row])
        }
    }

    /// Thirty days are 2,592,000 s. The write is at 2,592,100 s: old ended a second before its limit of 100, and edge at it.
    @Test("A row whose end is more than thirty days before a write is deleted, and the rest come back oldest first")
    func thirtyDays() async throws {
        let recorder = try fresh()
        let old = run("old", to: 99, requests: 1), edge = run("edge", to: 100, requests: 1), new = run("new", to: 2_592_050, requests: 1)
        try await recorder.add(spent([edge, old]))
        #expect(try await recorder.runs(since: t) == [old, edge])
        try await recorder.add(spent([new], at: 2_592_100))
        #expect(try await recorder.runs(since: t) == [edge, new])
        #expect(try await recorder.runs(since: t + 101) == [new])
    }

    @Test("An agent type is kept without the email address in it, and cut at 100 characters")
    func typeWithAnAddress() async throws {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        try await recorder.add(spent([run("t1", to: 1, requests: 1, type: "reviewer for person@example.com"), run("t2", to: 2, requests: 1, type: String(repeating: "x", count: 101))]))
        #expect(try await recorder.runs(since: t).map(\.type) == ["reviewer for [email removed]", String(repeating: "x", count: 100)])
        try recorder.close()
        #expect(try !AddressTests.holdsAddress(file))
    }

    @Test("A word that a later build wrote reads as unknown, and the row still reads")
    func laterWord() async throws {
        let recorder = try fresh()
        try await recorder.add(spent([run("t1", to: 1, outcome: .answer, requests: 1)]))
        try await recorder.db.write { try $0.execute(sql: "UPDATE run SET kind = 'k', opened = 'o', outcome = 'e'") }
        let read = try #require(try await recorder.runs(since: t).first)
        #expect((read.kind, read.opened, read.outcome) == (.unknown, .unknown, .unknown))
    }

    // MARK: - The migration

    /// Every table but GRDB's own list of migrations, and every index but the one an opening makes, with its rows as text.
    static func contents(_ db: Database) throws -> [String: [String]] {
        let names = try String.fetchAll(db, sql: "SELECT name FROM sqlite_schema WHERE name NOT IN ('grdb_migrations', 'answerWithAtSign') AND sql IS NOT NULL")
        return try Dictionary(uniqueKeysWithValues: names.map { name in
            let sql = try String.fetchAll(db, sql: "SELECT sql FROM sqlite_schema WHERE name = ?", arguments: [name])
            let rows = try db.tableExists(name) ? Row.fetchAll(db, sql: "SELECT * FROM \(name)").map(\.description) : []
            return (name, sql + rows)
        })
    }

    /// A store at the fifth migration with a row in each table that a read answers from.
    func fifth() async throws -> (file: URL, contents: [String: [String]]) {
        let file = try LegacyFolder().store
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool, upTo: "5")
        let contents = try await pool.write { db in
            try db.execute(sql: """
                INSERT INTO account (id, provider, name, position, status) VALUES ('a', 'anthropic', 'Work', 0, 'connected');
                UPDATE store SET heldAccounts = 1;
                INSERT INTO reading (id, account, at, recordedAt, source, content) VALUES (1, 'a', 1, 1, 'poll', 'reading');
                INSERT INTO readingLimit (reading, position, period, used) VALUES (1, 0, 'week', 41);
                INSERT INTO answer (hash, bytes) VALUES ('h', CAST('{}' AS BLOB));
                INSERT INTO asking (id, account, at, trigger, tookMilliseconds, reading, answer) VALUES (1, 'a', 1, 'manual', 0, 1, 'h');
                INSERT INTO watch (start, "end") VALUES (1, 2);
                INSERT INTO spend VALUES (29400000, 1764499980, 'claude-opus-5-5', 0.5);
                INSERT INTO agentRun VALUES ('a1', 'claude-opus-5-5', 'high', 1, 2, 1.5);
                INSERT INTO removal (account) VALUES ('gone');
                """)
            return try Self.contents(db)
        }
        try pool.close()
        return (file, contents)
    }

    @Test("A store at the fifth migration opens at the sixth while another program reads it, with every earlier table as it was")
    func fifthToSixth() async throws {
        let (file, before) = try await fifth()
        var configuration = Configuration()
        configuration.allowsUnsafeTransactions = true
        let reader = try DatabaseQueue(path: file.path, configuration: configuration)
        try await reader.writeWithoutTransaction { db in
            try db.execute(sql: "BEGIN")
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM answer") == 1)
        }
        let earlier = try Recorder(readingOnly: file)
        #expect(try await earlier.runs(since: t) == [])
        try earlier.close()

        let recorder = try Recorder(file: file)
        #expect(try await recorder.db.read { try Recorder.schema.appliedMigrations($0) }.contains("6"))
        var after = try await recorder.db.read(Self.contents)
        #expect(after.removeValue(forKey: "run") != nil && after.removeValue(forKey: "runByEnd") != nil)
        #expect(after == before && before.count > 10)
        try await reader.writeWithoutTransaction { try $0.execute(sql: "COMMIT") }
        try reader.close()
        try recorder.close()
    }

    /// The row was written by the sixth version's own words, which name no later column. A version that knows no more writes the store after
    /// the seventh in the same way.
    @Test("A store at the sixth migration reads as it stands, gains the three columns with its rows as they were, and takes a row that leaves them out")
    func sixthToSeventh() async throws {
        let file = try LegacyFolder().store
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool, upTo: "6")
        func write(_ turn: String, _ db: Database) throws {
            try db.execute(sql: """
                INSERT INTO run (turn, agent, conversation, parent, kind, workflow, background, opened, whole, model, startedAt, endedAt, requests, first, last,
                                 input, written5m, written1h, read, output)
                VALUES (?, 'a1', 'c1', 'c1', 'workflow', 'wf1', 1, 'launch', 1, 'claude-opus-5-6', 1764000000, 1764000010, 1, 9000, 10000, 1, 2, 3, 4, 100)
                """, arguments: [turn])
        }
        try await pool.write { try write("t1", $0) }
        try pool.close()
        let earlier = try Recorder(readingOnly: file)
        #expect(try await earlier.runs(since: t) == [run("t1", to: 10, requests: 1)])
        try earlier.close()

        let recorder = try Recorder(file: file)
        let new = run("t2", to: 10, requests: 1, steps: 14, firstRead: 700, lastOutput: 90)
        try await recorder.add(spent([new]))
        try await recorder.db.write { try write("t3", $0) }
        #expect(try await recorder.runs(since: t) == [run("t1", to: 10, requests: 1), new, run("t3", to: 10, requests: 1)])
        try recorder.close()
    }

    /// The second statement of the migration makes the index `runByEnd`. One of that name stands already, so it fails.
    @Test("A sixth migration that fails in its second statement leaves the store as it was")
    func cutOff() async throws {
        let (file, _) = try await fifth()
        let pool = try DatabasePool(path: file.path)
        let before = try await pool.write { db in
            try db.execute(sql: "CREATE INDEX runByEnd ON watch (start)")
            return try Self.contents(db)
        }
        #expect(throws: DatabaseError.self) { try Recorder.schema.migrate(pool) }
        #expect(try await pool.read(Self.contents) == before)
        #expect(try await pool.read { try Recorder.schema.appliedMigrations($0) } == ["1", "2", "3", "4", "5"])
        try pool.close()
    }

    @Test("Version 1.4.0, which knows no table run, opens a store that holds one, and the row is still there when this one is back")
    func goingBack() async throws {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        let kept = run("t1", to: 10, outcome: .answer, requests: 1, briefChars: 6)
        try await recorder.add(spent([kept]))
        try recorder.close()
        let pool = try DatabasePool(path: file.path)
        try AddressTests.old.migrate(pool)
        try await pool.write { try $0.execute(sql: "DELETE FROM account; UPDATE store SET heldAccounts = 1") }
        try pool.close()
        let back = try Recorder(file: file)
        #expect(try await back.runs(since: t) == [kept])
        try back.close()
    }
}
