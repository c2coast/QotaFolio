import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The store's fifth migration, and the steps of a removal: the write of the list drops the row and notes the removal and
/// touches no reading, `forget` deletes the history, and `finishRemoval` clears the note. While the note stands an asking
/// that was on its way is refused, and what is read of all accounts leaves this one out. Each expected value is worked by hand.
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
}
