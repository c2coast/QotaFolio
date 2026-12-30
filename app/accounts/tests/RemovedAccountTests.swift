import Foundation
import Kit
@testable import QotaFolioKit
@testable import Store
import Testing

/// What a removal pressed in the app leaves on the Mac: nothing of the account in the store, and version 1.0.0's files as
/// 1.0.0 itself would have written them for the accounts that remain, in the App Group's folder and in the older one. What
/// is expected of the files is in `FirstVersionFiles`, which 1.0.0's own code wrote.
@MainActor
@Suite("What a removal leaves on the Mac")
struct RemovedAccountTests {
    typealias Files = FirstVersionFiles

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

    /// The app on a Mac with the three accounts, each with two readings, and with 1.0.0's files in both places.
    static func bench(isLane: Bool = false) async throws -> SignInBench {
        let all = [work, cafe, studio]
        let bench = try await SignInBench(holding: all, readings: all.flatMap { [reading($0, minutesAgo: 20), reading($0, minutesAgo: 10)] },
                                          isLane: isLane)
        try Files.write(Files.group.merging(Files.leftovers.map { ($0, Files.catalog) }) { $1 }, into: bench.mac.group)
        try Files.write(Files.older, into: bench.mac.older)
        return bench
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

    @Test("A removal leaves nothing of the account in the store and none of it in 1.0.0's files, in both places, and the others are as they were")
    func everythingIsGone() async throws {
        let bench = try await Self.bench()
        let spent = Spent(at: Polls.moment, week: ResetTime(Polls.moment + 86400), dollars: ["claude-opus-5-5": 0.5], finished: [])
        await bench.store.history?.keep(spent)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        #expect(bench.catalog.accounts.map(\.name) == ["Work", "Studio"])
        await bench.quit()

        #expect(try Files.read(bench.mac.group) == Files.groupAfter)
        #expect(try Files.read(bench.mac.older) == Files.olderAfter)
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == [])
        #expect(try await Self.tables(naming: Self.work, on: bench.mac) == ["account", "asking", "reading"])
        let reader = try Recorder(readingOnly: bench.mac.file)
        #expect(try await reader.readings() == [Self.work, Self.studio].map { [Self.reading($0, minutesAgo: 20), Self.reading($0, minutesAgo: 10)] })
        #expect(try await reader.work(since: Polls.moment - 86400).spend.isEmpty == false, "the record of work names no account and stays")
        try reader.close()
    }

    /// The Mac keeps a muted id in lower case, and a shown alert's key with the id in upper case.
    @Test("The account's mute and the alerts shown about it go with it, though 1.0.0's files cannot be written, and the others' stay", arguments: [false, true])
    func theAlerts(isLocked: Bool) async throws {
        let first = try await Self.bench()
        await first.quit()
        let (muted, shown) = ("settings.alerts.mutedAccountIDs.v1", "alerts.delivered.v1")
        let keys = [Self.work, Self.cafe, Self.studio].map { "back|\($0.id.rawValue)||week|1764000000|reset" }
        first.mac.defaults.set(["00000000-0000-4000-8000-00000000000b", "00000000-0000-4000-8000-00000000000c"], forKey: muted)
        first.mac.defaults.set(keys, forKey: shown)

        let bench = try await first.relaunched(), folders = [bench.mac.group, bench.mac.older]
        try Files.lock(folders, isLocked)
        defer { try? Files.lock(folders, false) }
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()
        #expect(bench.mac.defaults.stringArray(forKey: muted) == ["00000000-0000-4000-8000-00000000000c"])
        #expect(bench.mac.defaults.stringArray(forKey: shown) == [keys[0], keys[2]])
        #expect(bench.mac.alerts.withdrawn == [keys[1]])
        #expect(try await Self.unfinished(bench.mac) == (isLocked ? [Self.cafe.id] : []))
    }

    @Test("The removal finishes by itself, with no quit")
    func withNoQuit() async throws {
        let bench = try await Self.bench()
        // The launch's own look for a removal to finish is over.
        await bench.settled()
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        try await Self.finished(bench)
        #expect(try [bench.mac.group, bench.mac.older].map(Files.read) == [Files.groupAfter, Files.olderAfter])
        await bench.quit()
    }

    /// Returns once the running app has dropped the account and has no removal left to finish, and throws when that is not
    /// so in ten seconds.
    static func finished(_ bench: SignInBench) async throws {
        let end = ContinuousClock.now + .seconds(10)
        while true {
            await bench.catalog.drainPendingCommits()
            if try await bench.recorder.unfinishedRemovals() == [] { return }
            guard ContinuousClock.now < end else { throw SignInBench.NeverCame(what: "the end of the removal") }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// The store's writes stand still while the removal takes the account out of the files, and an asking of the account is
    /// among those that wait.
    @Test("An asking of the account that is still waiting to be recorded when it is removed is not kept, and the note stands until it was refused")
    func anAskingThatWaits() async throws {
        let bench = try await Self.bench()
        let history = try #require(bench.store.history)
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        history.forget(Self.studio.id, after: { for await _ in gate {} })
        let late = Self.reading(Self.cafe, minutesAgo: 0)
        history.record(Self.cafe.id, Asking(account: Self.cafe.id, at: late.at, trigger: .scheduled, took: .zero, outcome: .reading(late)), answer: nil)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        try await bench.until("the files are clean") { (try? Files.read(bench.mac.older)) == Files.olderAfter }
        try await Task.sleep(for: .milliseconds(100))
        #expect(try await bench.recorder.unfinishedRemovals() == [Self.cafe.id])

        open.finish()
        try await Self.finished(bench)
        await bench.quit()
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == [])
    }

    /// 1.0.0 looks for the file first: `SharedContainerMigration.run` copies the older folder's catalog and books back in when
    /// the App Group's has no `catalog.json`, and leaves both alone when it has one. Then its codec has to decode what is
    /// there, or it calls the catalog broken: schema version 1, five accounts at most, none twice. `FirstVersion.accounts`
    /// asks what its reader asks of the file.
    @Test("The last account removed leaves an emptied catalog, which 1.0.0 reads as a list of none that was moved already")
    func theLastAccount() async throws {
        let bench = try await Self.bench()
        for account in [Self.studio, Self.work, Self.cafe] { #expect(bench.coordinator.removeAccount(account.id) == nil) }
        await bench.quit()
        #expect(try Files.read(bench.mac.group)
            == ["catalog.json": Files.emptied, "usage-history.json": Files.emptied, "usage-snapshots.json": Files.emptied])
        #expect(try FirstVersion.accounts(at: bench.mac.group.appending(path: "catalog.json")).isEmpty)
        #expect(try Files.read(bench.mac.older) == Files.olderAfter, "the older folder's own account was never in the list, and stays")
        #expect(try await bench.onDisk().accounts == [])
        #expect(try await Self.unfinished(bench.mac) == [])
    }

    @Test("With every old file unwritable the account is gone at once, no file is half written and the note stays, and the next opening with the files writable finishes and clears it")
    func theFilesCannotBeWritten() async throws {
        let bench = try await Self.bench(), folders = [bench.mac.group, bench.mac.older]
        let before = try folders.map(Files.read)
        try Files.lock(folders, true)
        defer { try? Files.lock(folders, false) }

        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        #expect(bench.catalog.accounts.map(\.name) == ["Work", "Studio"])
        await bench.quit()
        #expect(bench.catalog.loadState == .loaded)
        #expect(try folders.map(Files.read) == before)
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == ["removal"])

        // An opening that still cannot write them leaves all of it as it is.
        let second = try await bench.relaunched()
        await second.quit()
        #expect(second.catalog.accounts.map(\.name) == ["Work", "Studio"])
        #expect(try folders.map(Files.read) == before)
        #expect(try await Self.unfinished(bench.mac) == [Self.cafe.id])

        try Files.lock(folders, false)
        let third = try await second.relaunched()
        try await Self.finished(third)
        #expect(try folders.map(Files.read) == [Files.groupAfter, Files.olderAfter])
        await third.quit()
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == [])
    }

    @Test("With a history that cannot be deleted the account is gone at once and everything else of it goes, the note stays, and the next launch that can deletes the history and clears it")
    func theHistoryCannotBeDeleted() async throws {
        let bench = try await Self.bench(), folders = [bench.mac.group, bench.mac.older]
        try await RemovalStoreTests.refuseDeletes(true, in: bench.recorder)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()
        #expect(bench.catalog.loadState == .loaded && bench.catalog.accounts.map(\.name) == ["Work", "Studio"])
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == ["asking", "reading", "removal"])
        #expect(try folders.map(Files.read) == [Files.groupAfter, Files.olderAfter])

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

    @Test("The quit finishes a removal that could not write the files when it was pressed")
    func theQuitFinishes() async throws {
        let bench = try await Self.bench(), folders = [bench.mac.group, bench.mac.older]
        try Files.lock(folders, true)
        defer { try? Files.lock(folders, false) }
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.settled()
        #expect(try Files.read(bench.mac.older) == Files.older)

        try Files.lock(folders, false)
        await bench.quit()
        #expect(try folders.map(Files.read) == [Files.groupAfter, Files.olderAfter])
        #expect(try await Self.unfinished(bench.mac) == [])
    }

    @Test("One folder that cannot be written does not keep the account in the other", arguments: [true, false])
    func oneFolderFails(groupFails: Bool) async throws {
        let bench = try await Self.bench()
        let locked = groupFails ? bench.mac.group : bench.mac.older
        let before = try Files.read(locked)
        try Files.lock([locked], true)
        defer { try? Files.lock([locked], false) }
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()
        #expect(try Files.read(locked) == before)
        #expect(try Files.read(groupFails ? bench.mac.older : bench.mac.group) == (groupFails ? Files.olderAfter : Files.groupAfter))
        #expect(try await Self.unfinished(bench.mac) == [Self.cafe.id])
    }

    /// What a line says after the account's hash, behind its code.
    static func said(_ line: Lines.Line) -> String {
        let after = line.text.range(of: " account=").map { line.text[$0.upperBound...].drop { $0 != " " } } ?? ""
        return line.code + after
    }

    /// The words after `reason=` are the system's own for a folder that takes no change, SQLite's for a delete that a trigger
    /// refused, whose own word is `full`, or this app's.
    @Test("The log says why a history was not deleted, and names each old file that could not be cleaned and each damaged book that was deleted, with its place and the reason, and holds no path, no id and no name")
    func theLogNamesTheFiles() async throws {
        let bench = try await Self.bench()
        try Files.write(["usage-history.json": String(Files.olderTrace.dropLast())], into: bench.mac.older)
        try Files.lock([bench.mac.group], true)
        defer { try? Files.lock([bench.mac.group], false) }
        try await RemovalStoreTests.refuseDeletes(true, in: bench.recorder)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()

        let lines = bench.mac.log.all
        #expect(Set(lines.map(Self.said)) == [
            #"removal.history_unfinished reason="1811 (constraint failed)""#,
            #"removal.file_unfinished file="a leftover copy" place=appGroup reason="Permission denied""#,
            #"removal.file_unfinished file="recommendation.json" place=appGroup reason="Permission denied""#,
            #"removal.file_unfinished file="catalog.json" place=appGroup reason="the folder takes no new file""#,
            #"removal.file_unfinished file="usage-history.json" place=appGroup reason="the folder takes no new file""#,
            #"removal.file_unfinished file="usage-snapshots.json" place=appGroup reason="the folder takes no new file""#,
            #"removal.damaged_book_deleted file="usage-history.json" place=sandbox reason="damaged""#,
        ])
        for secret in [Self.cafe.id.rawValue, Self.cafe.name, "acct-2", "/", ".tmp", ".catalog."] {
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
        let bench = try await Self.bench(), folders = [bench.mac.group, bench.mac.older]
        let before = try folders.map(Files.read)
        try Files.lock(folders, true)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()
        try Files.lock(folders, false)

        // An id in lower case refuses the whole list, as `StoredAccounts` says.
        let foreign = Self.account("d", "Foreign", order: 2, .init(accountKey: "acct-4", organizationKey: nil))
        try await Self.write([Self.work, Self.studio, foreign], on: bench.mac)
        let unreadable = try await bench.relaunched()
        #expect(unreadable.catalog.loadState == .unreadable)
        await unreadable.quit()
        #expect(try folders.map(Files.read) == before)
        #expect(try await Self.unfinished(bench.mac) == [Self.cafe.id])

        try await Self.write([Self.work, Self.studio], on: bench.mac)
        await (try await unreadable.relaunched()).quit()
        #expect(try folders.map(Files.read) == [Files.groupAfter, Files.olderAfter])
        #expect(try await Self.unfinished(bench.mac) == [])
    }

    private static func write(_ accounts: [Account], on mac: SignInBench.Mac) async throws {
        let recorder = try Recorder(file: mac.file)
        try await recorder.setAccounts(accounts)
        try recorder.close()
    }

    @Test("A write of the list that fails removes nothing: the account's history and 1.0.0's files stay, and nothing is noted")
    func theListIsNotWritten() async throws {
        let bench = try await Self.bench()
        let before = try [bench.mac.group, bench.mac.older].map(Files.read)
        try bench.recorder.close()
        _ = bench.coordinator.removeAccount(Self.cafe.id)
        await bench.quit()
        #expect(bench.catalog.loadState == .unreadable)
        #expect(try [bench.mac.group, bench.mac.older].map(Files.read) == before)
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == ["account", "asking", "identityInDoubt", "reading"])
    }

    @Test("A lane's removal leaves the recording's files as they are, and is finished")
    func aLane() async throws {
        let bench = try await Self.bench(isLane: true)
        let before = try [bench.mac.group, bench.mac.older].map(Files.read)
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()
        #expect(try [bench.mac.group, bench.mac.older].map(Files.read) == before)
        #expect(try await Self.tables(naming: Self.cafe, on: bench.mac) == [])
    }

    @Test("On a Mac that never had 1.0.0 a removal makes no file and no folder")
    func noFirstVersion() async throws {
        let bench = try await SignInBench(holding: [Self.work, Self.cafe])
        #expect(bench.coordinator.removeAccount(Self.cafe.id) == nil)
        await bench.quit()
        #expect(try FileManager.default.contentsOfDirectory(atPath: bench.mac.folder.path).filter { !$0.hasPrefix("history.sqlite") } == [])
        #expect(try await Self.unfinished(bench.mac) == [])
    }
}
