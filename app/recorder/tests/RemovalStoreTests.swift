import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The store's fifth migration, and the steps of a removal: the write of the list drops the row and notes the removal and
/// touches no reading, `forget` deletes the history, and `finishRemoval` clears the note. While the note stands an asking
/// that was on its way is refused, and what is read of all accounts leaves this one out. Version 1.25.0 still opens the
/// store, and a store that 1.25.0 wrote is read as before. Each expected value is worked by hand.
@Suite("The store and a removal")
struct RemovalStoreTests {
    static let t = Date(timeIntervalSince1970: 1_764_000_000)
    static let work = Account(id: AccountID("00000000-0000-4000-8000-00000000000A"), provider: .anthropic, name: "Work", order: 0,
                              status: .connected, identity: .init(accountKey: "acct-1", organizationKey: "org-1"), identityInDoubt: true)
    static let home = Account(id: AccountID("00000000-0000-4000-8000-00000000000B"), provider: .anthropic, name: "Home", order: 0,
                              status: .connected, identity: .init(accountKey: "acct-2", organizationKey: nil))

    /// The bytes that both accounts were sent, and those that each was sent alone.
    static let (both, workAlone, homeAlone) = (Data(#"{"seven_day":{}}"#.utf8), Data(#"{"plan":"max"}"#.utf8), Data(#"{"plan":"pro"}"#.utf8))

    static func read(_ account: Account, at minutes: Double) -> Asking {
        let at = t + minutes * 60
        return Asking(account: account.id, at: at, trigger: .scheduled, took: .zero, outcome: .reading(SentReading(
            account: account.id, at: at, limits: [
                .init(kind: .week, used: 40, resets: t + 3 * 86400), .init(kind: Limit.Kind(label: "Research", period: .week), used: 5, resets: nil),
            ])))
    }

    static func failed(_ account: Account, at minutes: Double) -> Asking {
        Asking(account: account.id, at: t + minutes * 60, trigger: .manual, took: .zero, outcome: .noReading(.unavailable))
    }

    /// Work and Home, each with a reading and a failed asking.
    static func holdingBoth(_ file: URL) async throws -> Recorder {
        let recorder = try Recorder(file: file)
        var home = home
        home.order = 1
        try await recorder.setAccounts([work, home])
        for (account, own) in [(work, workAlone), (home, homeAlone)] {
            try await recorder.record(read(account, at: 0), answer: own)
            try await recorder.record(failed(account, at: 1), answer: both)
        }
        return recorder
    }

    /// In place of a full disk, a trigger of SQLite's refuses each delete of a reading, or of another table's row, until it is
    /// taken away.
    static func refuseDeletes(_ isRefused: Bool, of table: String = "reading", in recorder: Recorder) async throws {
        try await recorder.db.write { try $0.execute(sql: isRefused
            ? "CREATE TRIGGER full BEFORE DELETE ON \(table) BEGIN SELECT RAISE(ABORT, 'full'); END" : "DROP TRIGGER full") }
    }

    /// In place of a history that takes seconds to delete, the delete of the first reading stands until the test lets it go,
    /// or for twenty seconds.
    static func holdDeletes(in recorder: Recorder) async throws -> HeldDelete {
        let held = HeldDelete()
        try await recorder.db.write { db in
            db.add(function: DatabaseFunction("hold", argumentCount: 0) { _ in
                held.stand()
                return nil
            })
            try db.execute(sql: "CREATE TEMP TRIGGER held BEFORE DELETE ON main.reading BEGIN SELECT hold(); END")
        }
        return held
    }

    final class HeldDelete: @unchecked Sendable {
        private let lock = NSLock(), gate = DispatchSemaphore(value: 0)
        private var began = false, ended = false

        /// The delete has begun and has not been let go.
        var stands: Bool { lock.withLock { began && !ended } }

        func letGo() { gate.signal() }

        fileprivate func stand() {
            guard lock.withLock({ began ? false : { began = true; return true }() }) else { return }
            _ = gate.wait(timeout: .now() + 20)
            lock.withLock { ended = true }
        }
    }

    /// Every table with a row that holds this text in any of its columns.
    static func tables(naming text: String, in recorder: Recorder) async throws -> [String] {
        try await recorder.db.read { db in
            let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name")
            return try tables.filter { table in
                try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\"").contains { "\($0)".contains(text) }
            }
        }
    }

    /// Every row of the tables that hold a history, as text.
    static func history(in recorder: Recorder) async throws -> [String] {
        try await recorder.db.read { db in
            try ["asking", "reading", "readingLimit", "labelledLimit", "answer"].flatMap { table in
                try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid").map { "\(table) \($0)" }
            }
        }
    }

    /// A history can be most of the store, and a disk with room for the list may have none for its delete.
    @Test("The write that drops an account notes the removal and touches no row of a reading, however long the history is")
    func theListsWriteIsSmall() async throws {
        let recorder = try await Self.holdingBoth(try Stores.new())
        for minutes in 2..<1000 { try await recorder.record(Self.read(Self.work, at: Double(minutes)), answer: nil) }
        let before = try await Self.history(in: recorder)
        let changes = try await recorder.db.write { $0.totalChangesCount }

        try await recorder.setAccounts([Self.home])

        #expect(try await Self.history(in: recorder) == before)
        // The note, the two rows of the accounts deleted, one written again, the doubt, and the mark that accounts were held.
        #expect(try await recorder.db.write { $0.totalChangesCount } - changes == 6)
        #expect(try await Self.tables(naming: Self.work.id.rawValue, in: recorder) == ["asking", "reading", "removal"])
        #expect(try await recorder.unfinishedRemovals() == [Self.work.id])
    }

    @Test("While a removal is noted, what is read of all accounts leaves the account out, though its history is still there")
    func aNotedRemovalIsNotRead() async throws {
        let recorder = try await Self.holdingBoth(try Stores.new())
        try await recorder.setAccounts([Self.home])
        #expect(try await recorder.recentReadings().map { $0.map(\.account) } == [[Self.home.id]])
        #expect(try await recorder.newestAskings() == [Self.failed(Self.home, at: 1)])
        #expect(try await recorder.work(since: Self.t).readings.map { $0.map(\.account) } == [[Self.home.id]])
    }

    @Test("The history of a removed account goes whole, what another account was sent too stays, and then the note goes")
    func theHistoryGoes() async throws {
        let recorder = try await Self.holdingBoth(try Stores.new())
        #expect(try await Self.tables(naming: Self.work.id.rawValue, in: recorder) == ["account", "asking", "identityInDoubt", "reading"])

        try await recorder.setAccounts([Self.home])
        try await recorder.forget(Self.work.id)

        #expect(try await Self.tables(naming: Self.work.id.rawValue, in: recorder) == ["removal"])
        #expect(try await recorder.unfinishedRemovals() == [Self.work.id])
        #expect(try await recorder.askings(of: Self.home.id) == [Self.read(Self.home, at: 0), Self.failed(Self.home, at: 1)])
        #expect(try await recorder.answered().map(\.answer) == [Self.homeAlone, Self.both])
        #expect(try await recorder.db.read { try Int.fetchAll($0, sql: "SELECT COUNT(*) FROM readingLimit UNION ALL SELECT COUNT(*) FROM labelledLimit") } == [1, 1])

        try await recorder.finishRemoval(of: Self.work.id)
        #expect(try await recorder.unfinishedRemovals() == [])
        #expect(try await Self.tables(naming: Self.work.id.rawValue, in: recorder) == [])
    }

    @Test("A list that the store refuses drops no account, deletes no history and notes nothing")
    func aRefusedListRemovesNothing() async throws {
        let recorder = try await Self.holdingBoth(try Stores.new())
        let (accounts, history) = (try await recorder.accounts(), try await Self.history(in: recorder))
        await #expect(throws: (any Error).self) { try await recorder.setAccounts([Self.home, Self.home]) }
        #expect(try await recorder.accounts() == accounts)
        #expect(try await Self.history(in: recorder) == history)
        #expect(try await recorder.unfinishedRemovals() == [])
    }

    @Test("An asking that reaches the store after its account was removed is not kept, and another account's is")
    func anAskingOnItsWay() async throws {
        let recorder = try await Self.holdingBoth(try Stores.new())
        try await recorder.setAccounts([Self.home])
        try await recorder.forget(Self.work.id)
        try await recorder.record(Self.read(Self.work, at: 2), answer: Self.workAlone)
        try await recorder.record(Self.read(Self.home, at: 2), answer: Self.homeAlone)
        #expect(try await Self.tables(naming: Self.work.id.rawValue, in: recorder) == ["removal"])
        #expect(try await recorder.answered().map(\.answer) == [Self.homeAlone, Self.both, Self.homeAlone])
    }

    @Test("Version 1.25.0 opens a store with the fifth migration and writes its accounts and an asking, and the note is still there for this version")
    func goingBack() async throws {
        let file = try Stores.new()
        let recorder = try await Self.holdingBoth(file)
        try await recorder.setAccounts([Self.home])
        try recorder.close()

        // 1.25.0's migrator registers the first four migrations, and its `setAccounts` and `record` make these writes.
        let old = {
            var migrator = DatabaseMigrator()
            for name in ["1", "2", "3", "4"] { migrator.registerMigration(name) { _ in Issue.record("1.25.0 ran migration \(name) again") } }
            return migrator
        }()
        let pool = try DatabasePool(path: file.path)
        try old.migrate(pool)
        try await pool.write { db in
            #expect(try old.hasCompletedMigrations(db))
            try db.execute(sql: """
                DELETE FROM account;
                INSERT INTO account (id, provider, name, position, status, failedRevision, identityAccount, identityOrganization)
                  VALUES (?, 'anthropic', 'Office', 0, 'connected', NULL, 'acct-2', NULL);
                DELETE FROM identityInDoubt;
                UPDATE store SET heldAccounts = 1;
                INSERT INTO asking (account, at, trigger, tookMilliseconds, reason) VALUES (?, 1764000120, 'scheduled', 0, 'unavailable');
                """, arguments: [Self.home.id.rawValue, Self.home.id.rawValue])
        }
        try pool.close()

        let back = try Recorder(file: file)
        var office = Self.home
        office.name = "Office"
        #expect(try await back.accounts() == .held([office]))
        #expect(try await back.askings(of: Self.home.id).count == 3)
        #expect(try await back.unfinishedRemovals() == [Self.work.id])
        try back.close()
    }

    @Test("A store that 1.25.0 wrote, opened to read only, reads its accounts and readings as before, and is not migrated")
    func readingAStoreAtTheFourth() async throws {
        let file = try Stores.new()
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool, upTo: "4")
        try await pool.write { db in
            try db.execute(sql: """
                INSERT INTO account (id, provider, name, position, status, identityAccount) VALUES (?, 'anthropic', 'Home', 0, 'connected', 'acct-2');
                UPDATE store SET heldAccounts = 1;
                INSERT INTO reading (id, account, at, recordedAt, source, content) VALUES (1, ?, 1764000000, 1764000000, 'poll', 'one');
                INSERT INTO readingLimit (reading, position, period, used, resets) VALUES (1, 0, 'week', 40, 1764259200);
                """, arguments: [Self.home.id.rawValue, Self.home.id.rawValue])
        }
        try pool.close()

        let reader = try Recorder(readingOnly: file)
        #expect(try await reader.accounts() == .held([Self.home]))
        #expect(try await reader.recentReadings() == [[
            SentReading(account: Self.home.id, at: Self.t, limits: [.init(kind: .week, used: 40, resets: Self.t + 3 * 86400)]),
        ]])
        try reader.close()
        let check = try DatabasePool(path: file.path)
        #expect(try await check.read { try Recorder.schema.appliedMigrations($0) } == ["1", "2", "3", "4"])
        try check.close()
    }
}
