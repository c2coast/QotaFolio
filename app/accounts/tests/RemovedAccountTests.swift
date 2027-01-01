import Foundation
import Kit
@testable import QotaFolioKit
@testable import Store
import Testing

/// What a removal pressed in the app leaves on the Mac: nothing of the account in the store, and none of its alerts. In
/// place of a full disk, `RemovalStoreTests.refuseDeletes` refuses the delete of its history.
@MainActor
@Suite("What a removal leaves on the Mac")
struct RemovedAccountTests {
    static let work = account("A", "Work", order: 0, .init(accountKey: "acct-1", organizationKey: "org-1"))
    static let cafe = account("B", "Café", order: 1, .init(accountKey: "acct-2", organizationKey: nil))
    static let studio = account("C", "Studio", order: 2, .init(accountKey: "acct-3", organizationKey: nil))

    static func account(_ last: String, _ name: String, order: Int, _ identity: Account.ProviderIdentity) -> Account {
        Account(id: AccountID("00000000-0000-4000-8000-00000000000\(last)"), provider: .anthropic, name: name, order: order,
                status: .connected, identity: identity, identityInDoubt: last == "B")
    }

    static func reading(_ account: Account, minutesAgo: Double) -> SentReading {
        SentReading(account: account.id, at: Polls.moment - minutesAgo * 60, limits: [.init(kind: .week, used: 40, resets: Polls.moment + 86400)])
    }

    /// The app on a Mac with the three accounts, each with two readings.
    static func bench() async throws -> SignInBench {
        let all = [work, cafe, studio]
        return try await SignInBench(holding: all, readings: all.flatMap { [reading($0, minutesAgo: 20), reading($0, minutesAgo: 10)] })
    }

    /// The tables of the store that name the account, by its id or by its identity, once the app has quit.
    static func tables(naming account: Account, on mac: SignInBench.Mac) async throws -> Set<String> {
        let reader = try Recorder(readingOnly: mac.file)
        defer { try? reader.close() }
        return try await tables(naming: account, in: reader)
    }

    static func tables(naming account: Account, in reader: Recorder) async throws -> Set<String> {
        Set(try await RemovalStoreTests.tables(naming: account.id.rawValue, in: reader)
                   + RemovalStoreTests.tables(naming: #require(account.identity).accountKey, in: reader))
    }

    static func unfinished(_ mac: SignInBench.Mac) async throws -> [AccountID] {
        let reader = try Recorder(readingOnly: mac.file)
        defer { try? reader.close() }
        return try await reader.unfinishedRemovals()
    }

    @Test("A removal leaves nothing of the account in the store, and the others are as they were")
    func everythingIsGone() async throws {
        let bench = try await Self.bench()
        let spent = Spent(at: Polls.moment, week: ResetTime(Polls.moment + 86400), dollars: ["claude-opus-5-5": 0.5], finished: [])
        await bench.store.history?.keep(spent)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        #expect(bench.catalog.accounts.map(\.name) == ["Work", "Studio"])
        await bench.quit()

        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == [])
        #expect(try await Self.tables(naming: Self.work, on: bench.mac) == ["account", "asking", "reading"])
        let reader = try Recorder(readingOnly: bench.mac.file)
        #expect(try await reader.readings() == [Self.work, Self.studio].map { [Self.reading($0, minutesAgo: 20), Self.reading($0, minutesAgo: 10)] })
        #expect(try await reader.work(since: Polls.moment - 86400).spend.isEmpty == false, "the record of work names no account and stays")
        try reader.close()
    }

    /// The Mac keeps a muted id in lower case, and a shown alert's key with the id in upper case.
    @Test("The account's mute and the alerts shown about it go with it, though its history cannot be deleted, and the others' stay", arguments: [false, true])
    func theAlerts(isRefused: Bool) async throws {
        let first = try await Self.bench()
        await first.quit()
        let (muted, shown) = ("settings.alerts.mutedAccountIDs.v1", "alerts.delivered.v1")
        let keys = [Self.work, Self.cafe, Self.studio].map { "back|\($0.id.rawValue)||week|1764000000|reset" }
        first.mac.defaults.set(["00000000-0000-4000-8000-00000000000b", "00000000-0000-4000-8000-00000000000c"], forKey: muted)
        first.mac.defaults.set(keys, forKey: shown)

        let bench = try await first.relaunched()
        if isRefused { try await RemovalStoreTests.refuseDeletes(true, in: bench.recorder) }
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()
        #expect(bench.mac.defaults.stringArray(forKey: muted) == ["00000000-0000-4000-8000-00000000000c"])
        #expect(bench.mac.defaults.stringArray(forKey: shown) == [keys[0], keys[2]])
        #expect(bench.mac.alerts.withdrawn == [keys[1]])
        #expect(try await Self.unfinished(bench.mac) == (isRefused ? [Self.cafe.id] : []))
    }

    @Test("The removal finishes by itself, with no quit")
    func withNoQuit() async throws {
        let bench = try await Self.bench()
        // The launch's own look for a removal to finish is over.
        await bench.settled()
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        try await Self.finished(bench)
        await bench.quit()
    }

    /// Returns once the running app has dropped the account and has no removal left to finish.
    static func finished(_ bench: SignInBench) async throws {
        try await until("the end of the removal") {
            await bench.catalog.drainPendingCommits()
            return try await bench.recorder.unfinishedRemovals() == []
        }
    }

    /// Returns once the store says so, and throws when it does not in ten seconds.
    static func until(_ what: String, _ holds: () async throws -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(10)
        while try await !holds() {
            guard ContinuousClock.now < end else { throw SignInBench.NeverCame(what: what) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// The history's own writes stand still while the removal deletes the account's readings, and an asking of the account
    /// is among those that wait.
    @Test("An asking of the account that is still waiting to be recorded when it is removed is not kept, and the note stands until it was refused")
    func anAskingThatWaits() async throws {
        let bench = try await Self.bench()
        let history = try #require(bench.store.history)
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        history.forget(Self.studio.id, after: { for await _ in gate {} })
        let late = Self.reading(Self.cafe, minutesAgo: 0)
        history.record(Self.cafe.id, Asking(account: Self.cafe.id, at: late.at, trigger: .scheduled, took: .zero, outcome: .reading(late)), answer: nil)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        try await Self.until("its history is deleted") { try await bench.recorder.askings(of: Self.cafe.id).isEmpty }
        try await Task.sleep(for: .milliseconds(100))
        #expect(try await bench.recorder.unfinishedRemovals() == [Self.cafe.id])

        open.finish()
        try await Self.finished(bench)
        await bench.quit()
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == [])
    }

    @Test("The last account removed leaves a list of none, and no removal to finish")
    func theLastAccount() async throws {
        let bench = try await Self.bench()
        for account in [Self.studio, Self.work, Self.cafe] { #expect(bench.coordinator.removeAccount(account.id) == nil) }
        await bench.quit()
        #expect(try await bench.onDisk().accounts == [])
        #expect(try await Self.unfinished(bench.mac) == [])
    }

    @Test("With a history that cannot be deleted the account is gone at once and the note stays, and the next launch that can deletes the history and clears it")
    func theHistoryCannotBeDeleted() async throws {
        let bench = try await Self.bench()
        try await RemovalStoreTests.refuseDeletes(true, in: bench.recorder)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()
        #expect(bench.catalog.loadState == .loaded && bench.catalog.accounts.map(\.name) == ["Work", "Studio"])
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == ["asking", "reading", "removal"])

        // A launch that still cannot shows nothing of the account.
        let second = try await bench.relaunched()
        #expect(second.catalog.accounts.map(\.name) == ["Work", "Studio"])
        second.store.history?.restoreReadings()
        #expect(Set(second.store.readings.keys) == [Self.work.id, Self.studio.id])
        await second.settled()
        #expect(try await second.recorder.unfinishedRemovals() == [Self.cafe.id])
        try await RemovalStoreTests.refuseDeletes(false, in: second.recorder)
        // A launch, and not this one's quit, has to finish it.
        try second.recorder.close()

        let third = try await second.relaunched()
        try await Self.finished(third)
        #expect(try await Self.tables(naming: Self.cafe, in: third.recorder) == [])
        await third.quit()
        #expect(try await Self.tables(naming: Self.work, on: bench.mac) == ["account", "asking", "reading"])
    }

    @Test("The quit finishes a removal that could not delete the history when it was pressed")
    func theQuitFinishes() async throws {
        let bench = try await Self.bench()
        try await RemovalStoreTests.refuseDeletes(true, in: bench.recorder)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.settled()
        #expect(try await bench.recorder.unfinishedRemovals() == [Self.cafe.id])

        try await RemovalStoreTests.refuseDeletes(false, in: bench.recorder)
        await bench.quit()
        #expect(try await Self.unfinished(bench.mac) == [])
    }

    /// What a line says after the account's hash, behind its code.
    static func said(_ line: Lines.Line) -> String {
        let after = line.text.range(of: " account=").map { line.text[$0.upperBound...].drop { $0 != " " } } ?? ""
        return line.code + after
    }

    /// The words after `reason=` are SQLite's for a delete that a trigger refused, whose own word is `full`.
    @Test("The log says why a history was not deleted, and holds no path, no id and no name")
    func theLogSaysWhyAHistoryStays() async throws {
        let bench = try await Self.bench()
        try await RemovalStoreTests.refuseDeletes(true, in: bench.recorder)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()

        let lines = bench.mac.log.all
        #expect(Set(lines.map(Self.said)) == [#"removal.history_unfinished reason="1811 (constraint failed)""#])
        for secret in [Self.cafe.id.rawValue, Self.cafe.name, "acct-2", "/"] {
            #expect(!lines.contains { $0.text.localizedCaseInsensitiveContains(secret) }, "the log holds \(secret)")
        }
        #expect(lines.allSatisfy { $0.level == .kept })
    }

    @Test("The log says why the note of a removal was not cleared")
    func theLogSaysWhyANoteStays() async throws {
        let bench = try await Self.bench()
        try await RemovalStoreTests.refuseDeletes(true, of: "removal", in: bench.recorder)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()
        #expect(Set(bench.mac.log.all.map(Self.said)) == [#"removal.store_unfinished reason="1811 (constraint failed)""#])
        #expect(try await Self.unfinished(bench.mac) == [Self.cafe.id])
    }

    /// The quit gives the removals two seconds and then closes the store, which waits for the delete. The limit is the test's
    /// own, a second after that. The runtime's is five seconds, on the same call.
    @Test("A quit goes on at its limit while the delete of a history still runs, and the next launch has nothing of the account left")
    func theQuitDoesNotHang() async throws {
        let bench = try await Self.bench()
        let held = try await RemovalStoreTests.holdDeletes(in: bench.recorder)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        try await bench.until("the delete began") { held.stands }

        let quit: Void? = await awaitWithinTerminationDeadline(.seconds(3)) { await bench.quit() }
        #expect(quit == nil && held.stands, "the limit came first, and the delete was still running")

        held.letGo()
        let next = try await bench.relaunched()
        try await Self.finished(next)
        await next.quit()
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == [])
    }

    @Test("A launch whose list cannot be read finishes nothing, and the launch that reads it again does")
    func anUnreadableList() async throws {
        let bench = try await Self.bench()
        try await RemovalStoreTests.refuseDeletes(true, in: bench.recorder)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()

        // An id in lower case refuses the whole list, as `StoredAccounts` says.
        let foreign = Self.account("d", "Foreign", order: 2, .init(accountKey: "acct-4", organizationKey: nil))
        try await Self.write([Self.work, Self.studio, foreign], on: bench.mac) { try await RemovalStoreTests.refuseDeletes(false, in: $0) }
        let unreadable = try await bench.relaunched()
        #expect(unreadable.catalog.loadState == .unreadable)
        await unreadable.quit()
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == ["asking", "reading", "removal"])

        try await Self.write([Self.work, Self.studio], on: bench.mac)
        await (try await unreadable.relaunched()).quit()
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == [])
    }

    private static func write(_ accounts: [Account], on mac: SignInBench.Mac, after step: (Recorder) async throws -> Void = { _ in }) async throws {
        let recorder = try Recorder(file: mac.file)
        try await step(recorder)
        try await recorder.setAccounts(accounts)
        try recorder.close()
    }

    @Test("A write of the list that fails removes nothing: the account's history stays, and nothing is noted")
    func theListIsNotWritten() async throws {
        let bench = try await Self.bench()
        try bench.recorder.close()
        _ = bench.coordinator.removeAccount(Self.cafe.id)
        await bench.quit()
        #expect(bench.catalog.loadState == .unreadable)
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == ["account", "asking", "identityInDoubt", "reading"])
    }
}
