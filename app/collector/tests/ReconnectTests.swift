import Foundation
import Kit
import OSLog
@testable import QotaFolioKit
import Store
import Testing

/// The reconnect rule on the paths the app runs: the catalog and the polling store over one store in a
/// temporary folder, the vault on the item store in memory. A reconnect is what the add
/// flow's coordinator does once the provider has answered or not: it marks the row connected on the new
/// sign-in, settles the rule, and resets the polling's lineage. The launch repair is the vault's sweep
/// with the catalog as its sink, then the rule with no identity, then the first reconcile of the store.
///
/// The coordinator refuses a reconnect that the provider says is another account's, so in the app that forgetting comes from
/// the identity backfill alone. `reconnect(signedIn: other)` holds what a forgetting does to the store and the card.
///
/// Each expected value is worked by hand from the rule: the account held two readings before, so a kept
/// history is those two, and a forgotten one is none.
@MainActor
@Suite("A reconnect and the account's history")
struct ReconnectTests {
    static let work = ReconnectRuleTests.work
    static let workRenamed = ReconnectRuleTests.workRenamed
    static let other = ReconnectRuleTests.other
    static let second = CredentialRevision(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000B2")!)
    static let account = Polls.claude

    /// The week at 40 percent twenty minutes before the moment, and at 41 ten minutes before it.
    static let held = [40.0, 41].enumerated().map { index, used in
        SentReading(account: account, at: Polls.moment - 1200 + 600 * Double(index),
                    limits: [.init(kind: .week, used: used, resets: Polls.moment + 3 * 86400)])
    }

    /// The account Work, signed in as `work`, connected on `Polls.revision` or waiting for a sign-in
    /// that failed on it, holding `held`; the vault's item holds the sign-in given.
    @MainActor
    final class Bench {
        let folder: URL
        let signIn: CredentialRevision
        let catalog: AccountCatalog
        let vault: QotaFolioTokenVault
        let store: AccountsStore

        convenience init(status: Account.Status, signIn: CredentialRevision) async throws {
            let folder = FileManager.default.temporaryDirectory.appending(path: "reconnect-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let recorder = try Recorder(file: folder.appending(path: "history.sqlite"))
            try await recorder.setAccounts([Account(
                id: ReconnectTests.account, provider: .anthropic, name: "Work", order: 0, status: status,
                identity: .init(accountKey: "acct-work", organizationKey: "org-work", emailAddress: "work@example.com"))])
            for reading in ReconnectTests.held {
                try await recorder.record(Asking(account: ReconnectTests.account, at: reading.at, trigger: .scheduled, took: .seconds(2),
                                                 outcome: .reading(reading)), answer: nil)
            }
            try await self.init(folder: folder, recorder: recorder, signIn: signIn)
        }

        /// The app on the store in the folder, as a launch opens it.
        init(folder: URL, recorder: Recorder, signIn: CredentialRevision) async throws {
            (self.folder, self.signIn) = (folder, signIn)
            catalog = AccountCatalog(recorder: recorder)
            await catalog.load()

            let clock = StandingClock(at: Polls.moment)
            let network = ProviderEndpointGuard(underlying: Servers([:]), log: Unheard())
            let claude = Polls.signIns[0]
            vault = QotaFolioTokenVault(
                itemStore: try InMemoryItemStore(seeding: [
                    SeededSignIn(account: claude.account, revision: signIn, receivedAt: claude.receivedAt, provider: claude.provider,
                                 access: claude.access, refresh: claude.refresh, expiresAt: claude.expiresAt,
                                 providerAccount: claude.providerAccount),
                ]),
                transport: network, now: { Polls.moment }, sink: catalog, log: nil, revokers: [:])
            let record = try await UsageRecord.open(recorder, now: { Polls.moment },
                                                    log: Logger(subsystem: "net.c2coast.QotaFolio.tests", category: "reconnect"))
            store = AccountsStore(
                clock: clock, vault: vault, transport: network, appVersion: "1.4.0", subsystem: "net.c2coast.QotaFolio.tests",
                activityLease: Unleased(), pathMonitorFactory: { StillPath() },
                systemConditions: { PollingSystemConditions(isLowPowerModeEnabled: false, thermalPressure: .nominal) },
                displayVisibilityProbe: { DisplayVisibility(areScreensAsleep: false, isSessionLocked: false) },
                history: record)
        }

        /// Stops the polling, and closes the store once every
        /// write is kept: the history's, then the list's, which a kept forgetting writes last.
        func quit() async {
            store.stop()
            await store.history?.settled()
            await catalog.drainPendingCommits()
            await store.closeHistory()
        }

        /// The app quit with every write so far kept, and launched again on the same store.
        func relaunched() async throws -> Bench {
            await quit()
            return try await Bench(folder: folder, recorder: Recorder(file: folder.appending(path: "history.sqlite")), signIn: signIn)
        }

        /// What the coordinator does when a reconnect's sign-in lands, with the identity the provider gave.
        func reconnect(signedIn: Account.ProviderIdentity?) {
            catalog.markConnected(Polls.claude, revision: ReconnectTests.second)
            Reconnect.settle(Polls.claude, signedIn: signedIn, catalog: catalog, store: store)
            store.reconcile(accounts: catalog.accounts, reauthenticated: [Polls.claude: ReconnectTests.second])
        }

        /// What the identity backfill does with the provider's later answer.
        func backfill(answer: Account.ProviderIdentity?) {
            Reconnect.settle(Polls.claude, signedIn: answer, catalog: catalog, store: store)
        }

        /// The store once every write is in and the polling has stopped, read again as a
        /// relaunch reads it: the account's readings, and the account.
        func kept() async throws -> (readings: [SentReading], account: Account) {
            await quit()
            let reader = try Recorder(readingOnly: folder.appending(path: "history.sqlite"))
            defer {
                try? reader.close()
                try? FileManager.default.removeItem(at: folder)
            }
            guard case .loaded(let accounts) = StoredAccounts(try await reader.accounts()) else { throw AccountCatalogTests.NotHeld() }
            return (try await reader.readings().first ?? [], try #require(accounts.only, "the store holds one account"))
        }
    }

    /// A bench whose account is connected and known to the polling, as at any moment after launch.
    func running() async throws -> Bench {
        let bench = try await Bench(status: .connected, signIn: Polls.revision)
        bench.store.reconcile(accounts: bench.catalog.accounts, reauthenticated: [:])
        return bench
    }

    @Test("A reconnect to the same account keeps its history, and the row takes the sign-in's email")
    func theSameAccount() async throws {
        let bench = try await running()
        bench.reconnect(signedIn: Self.workRenamed)
        let kept = try await bench.kept()
        #expect(kept.readings == Self.held)
        #expect(kept.account.identity == Self.workRenamed && !kept.account.identityInDoubt)
    }

    @Test("A reconnect to another account forgets the history, and the row takes the new identity once the forgetting is kept")
    func anotherAccount() async throws {
        let bench = try await running()
        bench.reconnect(signedIn: Self.other)
        // The first of the forgetting's three writes: the row in doubt, its identity the earlier one.
        #expect(bench.catalog.accounts.only?.identity == Self.work && bench.catalog.accounts.only?.identityInDoubt == true)
        let kept = try await bench.kept()
        #expect(kept.readings == [])
        #expect(kept.account.identity == Self.other && !kept.account.identityInDoubt)
    }

    @Test("A reconnect to another account takes the old account's numbers off the card at once, and one to the same keeps them")
    func theCardsNumbers() async throws {
        for (signedIn, shown) in [(Self.other, nil), (Self.workRenamed, Self.held)] {
            let bench = try await running()
            bench.store.start()
            #expect(bench.store.readings[Polls.claude] == Self.held)
            bench.reconnect(signedIn: signedIn)
            #expect(bench.store.readings[Polls.claude] == shown)
            _ = try await bench.kept()
        }
    }

    /// Three writes stand around the forgetting, and each publishes every account: before it one of
    /// another account and one of this account, a reading of the sign-in before, and after it another one
    /// of the other account. The store that keeps no forgetting has closed, and keeps none of the three.
    @Test("Another account's numbers stay off the card through every write around their forgetting, kept or not", arguments: [true, false])
    func theNumbersStayOff(kept: Bool) async throws {
        let bench = try await running()
        let history = try #require(bench.store.history), publish = history.onPublish
        history.restoreReadings()
        #expect(bench.store.readings[Polls.claude] == Self.held)
        if !kept { await bench.store.closeHistory() }
        var shown: [[SentReading]?] = []
        history.record(Polls.codex, Self.asking(of: Polls.codex, .noReading(.unavailable)), answer: nil)
        history.record(Polls.claude, Self.asking(of: Polls.claude, .reading(Self.held[1])), answer: nil)
        history.onPublish = { readings, askings in
            publish?(readings, askings)
            shown.append(bench.store.readings[Polls.claude])
        }
        bench.reconnect(signedIn: Self.other)
        history.record(Polls.codex, Self.asking(of: Polls.codex, .noReading(.unavailable)), answer: nil)
        await history.settled()
        #expect(shown.count > 3 && shown.allSatisfy { $0 == nil }, "\(shown.map { $0?.count })")
        #expect(bench.store.askings[Polls.claude] == nil)
        #expect(bench.store.askings[Polls.codex] != nil)
        _ = try await bench.kept()
    }

    /// The asking found no sign-in in the Keychain. Its write is kept when the new sign-in lands, or still
    /// waits.
    @Test("A new sign-in leaves no failed asking from before it on the card, and keeps the numbers", arguments: [true, false])
    func theAskingBefore(kept: Bool) async throws {
        let bench = try await running()
        let history = try #require(bench.store.history)
        history.restoreReadings()
        history.record(Polls.claude, Self.asking(of: Polls.claude, .noReading(.misconfigured)), answer: nil)
        func now() throws -> AccountNow {
            AccountNow(try #require(bench.catalog.accounts.only), readings: bench.store.readings[Polls.claude] ?? [],
                       asked: bench.store.askings[Polls.claude], words: TimeWords(timeZone: .gmt, now: Polls.moment))
        }
        if kept {
            await history.settled()
            #expect(try now().step == .openSettings)
        }
        bench.reconnect(signedIn: Self.workRenamed)
        #expect(try now().standing == .read)
        await history.settled()
        #expect(try now().standing == .read)
        #expect(bench.store.readings[Polls.claude] == Self.held)
        _ = try await bench.kept()
    }

    /// An asking of the account that ended at the moment.
    static func asking(of account: AccountID, _ outcome: Asking.Outcome) -> Asking {
        Asking(account: account, at: Polls.moment, trigger: .scheduled, took: .seconds(1), outcome: outcome)
    }

    @Test("A reconnect the provider did not answer for keeps the history and the old identity, in doubt")
    func newUnknown() async throws {
        let bench = try await running()
        bench.reconnect(signedIn: nil)
        let kept = try await bench.kept()
        #expect(kept.readings == Self.held)
        #expect(kept.account.identity == Self.work && kept.account.identityInDoubt)
    }

    @Test("A reconnect of an account that never had an identity keeps the history and takes the new one")
    func oldUnknown() async throws {
        let bench = try await running()
        bench.catalog.recordProviderIdentity(nil, inDoubt: false, for: Polls.claude)
        bench.reconnect(signedIn: Self.other)
        let kept = try await bench.kept()
        #expect(kept.readings == Self.held)
        #expect(kept.account.identity == Self.other && !kept.account.identityInDoubt)
    }

    @Test("The backfill's later answer of the same account clears the doubt and keeps the history, and asking again changes nothing")
    func laterTheSame() async throws {
        let bench = try await running()
        bench.reconnect(signedIn: nil)
        bench.backfill(answer: nil)
        bench.backfill(answer: Self.work)
        bench.backfill(answer: Self.work)
        let kept = try await bench.kept()
        #expect(kept.readings == Self.held)
        #expect(kept.account.identity == Self.work && !kept.account.identityInDoubt)
    }

    @Test("A crash after the forgetting's first write leaves the row in doubt, and the launch's asking again ends as a finished forgetting")
    func aCrashMidForgetting() async throws {
        let bench = try await running()
        // The state the first write alone leaves: the new sign-in connected, its row in doubt with the
        // earlier identity, and the history whole, as a crash before the forgetting leaves the store.
        bench.catalog.markConnected(Polls.claude, revision: Self.second)
        bench.catalog.recordProviderIdentity(Self.work, inDoubt: true, for: Polls.claude)
        let launched = try await bench.relaunched()
        #expect(launched.catalog.accounts.only?.identityInDoubt == true)

        launched.store.reconcile(accounts: launched.catalog.accounts, reauthenticated: [:])
        launched.backfill(answer: Self.other)
        let kept = try await launched.kept()
        #expect(kept.readings == [])
        #expect(kept.account.identity == Self.other && !kept.account.identityInDoubt)
    }

    @Test("A sign-in the sweep repairs at launch keeps the history in doubt, and a later answer of another account forgets it then")
    func theLaunchRepair() async throws {
        // Work's sign-in failed on the first revision, and the second landed before a crash recorded it.
        let bench = try await Bench(status: .needsSignIn(failedRevision: Polls.revision.rawValue.uuidString), signIn: Self.second)
        let records = try bench.catalog.accounts.map {
            CredentialReconcileRecord(reference: try #require(CredentialReference(accountID: $0.id)), accountID: $0.id, provider: $0.provider,
                                      failedRevision: Polls.revision)
        }
        let outcome = await bench.vault.reconcile(records)
        #expect(outcome == .completed(reauthenticated: [Polls.claude: Self.second]))
        guard case .completed(let repaired) = outcome else { return }
        // What the launch does with what the sweep repaired, before the store's first reconcile.
        for id in repaired.keys {
            Reconnect.settle(id, signedIn: nil, catalog: bench.catalog, store: bench.store)
        }
        bench.store.reconcile(accounts: bench.catalog.accounts, reauthenticated: repaired)
        #expect(bench.catalog.accounts.only?.status == .connected)
        #expect(bench.catalog.accounts.only?.identityInDoubt == true)

        bench.backfill(answer: Self.other)
        let kept = try await bench.kept()
        #expect(kept.readings == [])
        #expect(kept.account.identity == Self.other && !kept.account.identityInDoubt)
    }
}

/// An activity lease that takes nothing of the Mac.
@MainActor
final class Unleased: ProcessActivityLeasing {
    func begin(reason: StaticString, isUserInitiated: Bool) {}
    func end() {}
}

/// A network path that never says anything.
@MainActor
final class StillPath: NetworkPathMonitoring {
    let statusUpdates = AsyncStream<Bool> { _ in }
    func start() {}
    func cancel() {}
}
