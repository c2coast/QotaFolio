import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// A store that an earlier version filled from version 1.0.0's files, twice, and then kept for a month: the store of the one
/// Mac that the app runs on. The import is gone from the app, and what it wrote stays and is read. The rows are written by
/// hand, as that version left them, and so is each expected value.
@Suite("A store that an import from 1.0.0 once filled")
struct ImportedStoreTests {
    static let work = AccountID("00000000-0000-4000-8000-00000000000A")
    static let home = AccountID("00000000-0000-4000-8000-00000000000B")
    static let t = Date(timeIntervalSince1970: 1_764_000_000)
    static let session = Limit.Kind(model: nil, period: .session)

    /// Work's readings: the trace's at 0, 20 and 40 minutes, the trace's again at 20 from another copy of the files, which held
    /// Fable alone, the last poll of 1.0.0 at 40, whole, and a poll of the app's own at 60. The index and the mark are what the
    /// version before this one left: it kept the answers with an at sign at hand, and had written the store anew.
    static func write(_ db: Database) throws {
        try db.execute(sql: """
            INSERT INTO account (id, provider, name, position, status, identityAccount, identityOrganization) VALUES
              ('\(work.rawValue)', 'anthropic', 'Work', 0, 'connected', 'acct-1', 'org-1'), ('\(home.rawValue)', 'openai', 'Home', 1, 'needsSignIn', NULL, NULL);
            UPDATE store SET heldAccounts = 1;
            INSERT INTO reading (id, account, at, recordedAt, source, content) VALUES
              (1, '\(work.rawValue)', 1764000000, 1764100000, 'legacyHistory', 'a'), (2, '\(work.rawValue)', 1764001200, 1764100000, 'legacyHistory', 'b'),
              (3, '\(work.rawValue)', 1764002400, 1764100000, 'legacyHistory', 'c'), (5, '\(work.rawValue)', 1764001200, 1764100060, 'legacyHistory', 'e');
            INSERT INTO reading (id, account, at, recordedAt, source, content, plan, extraEnabled, extraMonthlyLimit, extraUsedCredits, credits, creditsDollars)
              VALUES (4, '\(work.rawValue)', 1764002400, 1764100000, 'legacySnapshot', 'd', 'Max 5x', 1, 50, 12.5, 7, 0.7);
            INSERT INTO reading (id, account, at, recordedAt, source, content) VALUES (6, '\(work.rawValue)', 1764003600, 1764003601, 'poll', 'f');
            INSERT INTO readingLimit (reading, position, model, period, used, resets, severity) VALUES
              (1, 0, NULL, 'week', 40, 1764259200, NULL), (2, 0, NULL, 'week', 41.5, 1764259200, NULL), (3, 0, NULL, 'week', 43, 1764259200, NULL),
              (4, 0, NULL, 'session', 14, 1764014400, NULL), (4, 1, NULL, 'week', 43, 1764259201, 'warning'),
              (5, 0, 'Fable', 'week', 9, 1764259200, NULL), (6, 0, NULL, 'week', 44, 1764259200, NULL);
            INSERT INTO answer (hash, bytes) VALUES ('kept', CAST('{"email":"[email removed]","npm":"swift@6.4.4"}' AS BLOB));
            INSERT INTO asking (account, at, trigger, tookMilliseconds, reading, answer) VALUES ('\(work.rawValue)', 1764003600, 'scheduled', 1000, 6, 'kept');
            INSERT INTO migration (at, folders, outcome, accounts, readingsAdded, readingsPresent) VALUES
              (1764100000, '["/a"]', 'carried', 2, 4, 0), (1764100060, '["/b","/a"]', 'carried', 0, 1, 4);
            CREATE INDEX answerWithAtSign ON answer (hash) WHERE instr(bytes, x'40') > 0 OR instr(bytes, x'5c7530303430') > 0 OR instr(bytes, x'253430') > 0;
            """)
    }

    static func store() async throws -> URL {
        let file = try Stores.new()
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool)
        try await pool.write(write)
        try await pool.writeWithoutTransaction { try $0.execute(sql: "PRAGMA user_version = 1") }
        try pool.close()
        return file
    }

    /// The store's schema, its mark and each row of each table, as text.
    static func everything(_ db: Database) throws -> [String] {
        let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_schema WHERE type = 'table' ORDER BY name")
        return try String.fetchAll(db, sql: "SELECT concat_ws(' ', type, name, sql) FROM sqlite_schema ORDER BY name")
            + ["mark \(Int.fetchOne(db, sql: "PRAGMA user_version") ?? -1)"]
            + tables.flatMap { table in try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\"").map { "\(table) \($0)" } }
    }

    @Test("It opens as it stands: no row, no table, no index and no mark changes, the record of the import's runs among them")
    func opens() async throws {
        let file = try await Self.store()
        let pool = try DatabasePool(path: file.path)
        let before = try await pool.read(Self.everything)
        try pool.close()
        #expect(before.count { $0.hasPrefix("migration ") } == 2)

        let recorder = try Recorder(file: file)
        #expect(recorder.rewriteFailure == nil)
        #expect(try await recorder.db.read(Self.everything) == before)
        try recorder.close()
    }

    @Test("Its accounts and its readings read: one for each moment, the last poll of 1.0.0 over the trace's, and two copies of one as one")
    func reads() async throws {
        let recorder = try Recorder(file: try await Self.store())
        #expect(try await recorder.accounts() == .held([
            Account(id: Self.work, provider: .anthropic, name: "Work", order: 0, status: .connected, identity: .init(accountKey: "acct-1", organizationKey: "org-1")),
            Account(id: Self.home, provider: .openai, name: "Home", order: 1, status: .needsSignIn(failedRevision: nil), identity: nil),
        ]))

        let (t, resets) = (Self.t, Self.t + 3 * 86400)
        func read(_ minutes: Double, _ limits: [SentReading.Limit]) -> SentReading { SentReading(account: Self.work, at: t + minutes * 60, limits: limits) }
        let expected = [
            read(0, [.init(kind: .week, used: 40, resets: resets)]),
            read(20, [.init(kind: .week, used: 41.5, resets: resets), .init(kind: .modelWeek("Fable"), used: 9, resets: resets)]),
            SentReading(account: Self.work, at: t + 2400,
                        limits: [.init(kind: Self.session, used: 14, resets: t + 4 * 3600), .init(kind: .week, used: 43, resets: resets + 1, severity: .warning)],
                        plan: "Max 5x", extraUsage: .init(isEnabled: true, monthlyLimit: 50, usedCredits: 12.5, utilization: nil, currency: nil),
                        credits: .init(count: 7, dollars: 0.7)),
            read(60, [.init(kind: .week, used: 44, resets: resets)]),
        ]
        #expect(try await recorder.readings() == [expected])
        #expect(try await recorder.recentReadings() == [expected])
        #expect(try await recorder.newestAskings().map(\.outcome) == [.reading(expected[3])])
        try recorder.close()
    }
}
