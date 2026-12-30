import Foundation
import Kit
import OSLog
@testable import QotaFolioKit
import Store
import Testing

/// Signing in as a person meets it: the coordinator on the catalog and the polling store over one store in a temporary
/// folder, and on the vault over the item store in memory. The provider, the sign-ins and the monotonic clock are the
/// test's. Nothing here reaches the login Keychain, the network or the screen.
///
/// A test presses what a person presses, and then reads what is left: the accounts of the list, the sign-ins in the
/// Keychain, and the grants that the provider still holds good. It never reads in what order the code went.
@MainActor
final class SignInBench {
    /// The account Work, whose sign-in is `Polls.signIns[0]`.
    static let work = Polls.claude
    static let home = Bench.home

    /// What outlives one launch of the app: the store's folder, the Keychain, and what the provider granted and ended. The
    /// folder goes with it, so nothing that a cancelled attempt can hold after the test holds this.
    final class Mac: Sendable {
        let folder: URL
        let items: InMemoryItemStore
        /// The items as the vault reaches them, whose writes a test can hold.
        let keychain: HeldWrites
        let revocations = Revocations(takes: .milliseconds(30))
        let signIns = ScriptedSignIns()

        var file: URL { folder.appending(path: "history.sqlite") }

        /// Where version 1.0.0's files would be, and the older folder of the builds before it. A test writes them. With
        /// `isLane` the first is a recording's.
        var group: URL { folder.appending(path: "group", directoryHint: .isDirectory) }
        var older: URL { folder.appending(path: "older", directoryHint: .isDirectory) }
        let isLane: Bool

        /// The preferences and the notification centre. A test writes the lists before a launch reads them.
        var defaults: UserDefaults { UserDefaults(suiteName: folder.appending(path: "preferences").path)! }
        let alerts: Shown
        /// What each launch's removals said to the log.
        let log = Lines()

        @MainActor init(items: InMemoryItemStore, isLane: Bool) throws {
            self.isLane = isLane
            alerts = Shown()
            folder = FileManager.default.temporaryDirectory.appending(path: "sign-in-\(UUID().uuidString)")
            self.items = items
            keychain = HeldWrites(items)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        deinit { try? FileManager.default.removeItem(at: folder) }
    }

    let mac: Mac
    let network = Servers([:])
    let provider = AskedProvider()
    let clock = MovedClock()
    let recorder: Recorder
    let catalog: AccountCatalog
    let vault: QotaFolioTokenVault
    let store: AccountsStore
    let coordinator: AccountLifecycleCoordinator

    /// The app launched for the first time on a Mac that holds these accounts, sign-ins and readings.
    ///
    /// - Parameter patience: how long a sign-in waits for the provider to say whose it is. No test waits ten seconds, and a
    ///   test that does not name a length holds the answer itself.
    convenience init(holding accounts: [Account] = [], signIns: [SeededSignIn] = [], readings: [SentReading] = [],
                     patience: Duration = .seconds(600), isLane: Bool = false) async throws {
        let mac = try Mac(items: InMemoryItemStore(seeding: signIns), isLane: isLane)
        let recorder = try Recorder(file: mac.file)
        if !accounts.isEmpty { try await recorder.setAccounts(accounts) }
        for reading in readings {
            try await recorder.record(Asking(account: reading.account, at: reading.at, trigger: .scheduled, took: .seconds(2),
                                             outcome: .reading(reading)), answer: nil)
        }
        try recorder.close()
        try await self.init(mac: mac, patience: patience)
    }

    /// One launch, in the order of `ProductionAppRuntime`: the list, the sweep of the Keychain, the polling, the
    /// coordinator, and then the removals that an earlier launch did not finish.
    private init(mac: Mac, patience: Duration) async throws {
        self.mac = mac
        recorder = try Recorder(file: mac.file)
        catalog = AccountCatalog(recorder: recorder)
        await catalog.load()

        let transport = ProviderEndpointGuard(underlying: network, log: Unheard())
        vault = QotaFolioTokenVault(itemStore: mac.keychain, transport: transport, now: { Polls.moment }, sink: catalog, log: nil,
                                    revokers: [.anthropic: mac.revocations])
        let repaired = await LaunchSweep.run(catalog: catalog, vault: vault)

        let record = try await UsageRecord.open(recorder, now: { Polls.moment },
                                                log: Logger(subsystem: "net.c2coast.QotaFolio.tests", category: "sign-in"))
        store = AccountsStore(
            clock: network.clock, vault: vault, transport: transport, appVersion: "1.4.0", subsystem: "net.c2coast.QotaFolio.tests",
            activityLease: Unleased(), pathMonitorFactory: { StillPath() },
            systemConditions: { PollingSystemConditions(isLowPowerModeEnabled: false, thermalPressure: .nominal) },
            displayVisibilityProbe: { DisplayVisibility(areScreensAsleep: false, isSessionLocked: false) },
            history: record)
        for id in repaired.keys { Reconnect.settle(id, signedIn: nil, catalog: catalog, store: store) }
        store.reconcile(accounts: catalog.accounts, reauthenticated: repaired)

        let alerts = AlertDeliverer(store: store, catalog: catalog, preferences: AlertPreferences(defaults: mac.defaults), center: mac.alerts,
                                    clock: AppClock(saying: Polls.moment, at: Polls.moment), defaults: mac.defaults)
        coordinator = AccountLifecycleCoordinator(
            catalog: catalog, store: store, vault: vault,
            removed: RemovedAccounts(catalog: catalog, store: (recorder, record),
                                     files: mac.isLane ? .recorded(mac.group) : .left(mac.group, earlier: mac.older), alerts: alerts,
                                     log: mac.log),
            makeSignInFlow: { [signIns = mac.signIns] _ in signIns.next() },
            browser: PrintingBrowser(say: { _ in }), monotonic: clock, log: Unheard(),
            makeIdentitySource: { [provider] _ in provider }, providerIdentityDeadline: patience)
        coordinator.finishRemovals()
    }

    /// The app quit, and opened again on the same Mac.
    func relaunched() async throws -> SignInBench {
        await quit()
        return try await SignInBench(mac: mac, patience: .seconds(600))
    }

    /// The quit, in the order of `ProductionAppRuntime`: the coordinator's own wait, and then the store closes.
    func quit() async {
        await coordinator.beginOrdinaryShutdown()
        store.stop()
        await catalog.drainPendingCommits()
        await store.closeHistory()
    }

    // MARK: - What a person does

    /// Presses Add Account, types the name and presses Continue. The sign-in is what the attempt gets from the provider.
    func add(_ name: String, _ signIn: ScriptedSignIn) {
        mac.signIns.append(signIn)
        coordinator.beginAddFlow()
        #expect(coordinator.submitAdd(name: name, provider: signIn.provider) == nil)
    }

    /// Presses Reconnect on the account.
    func reconnect(_ id: AccountID, _ signIn: ScriptedSignIn) {
        mac.signIns.append(signIn)
        #expect(coordinator.beginReauth(id) == nil)
    }

    /// Presses Try again on a failure. The sign-in is what the attempt gets, if one begins.
    func retry(_ signIn: ScriptedSignIn) {
        mac.signIns.append(signIn)
        coordinator.retryActiveFlow()
    }

    /// Presses Escape while a sign-in is under way.
    func escape() {
        coordinator.cancelActiveFlow()
    }

    /// Stops the vault where it is until the test lets it go, as a Keychain that does not answer does. The provider's answer
    /// about a sign-in can then reach the app, and the vault's next step cannot begin.
    func stopTheVault() async -> VaultStop {
        let stop = VaultStop()
        Task { [vault] in await vault.stand(at: stop) }
        while !stop.isStanding.withLock({ $0 }) { await Task.yield() }
        return stop
    }

    // MARK: - What is left

    /// The items in the Keychain.
    var kept: Set<CredentialReference> { Set(mac.items.items.keys) }

    /// The items that the accounts of the list name.
    var named: Set<CredentialReference> { Self.items(of: catalog.accounts) }

    static func items(of accounts: [Account]) -> Set<CredentialReference> { Set(accounts.map { Bench.item($0.id) }) }

    func account(_ id: AccountID) throws -> Account {
        try #require(catalog.accounts.first { $0.id == id }, "the list holds the account")
    }

    /// The access token of the sign-in saved under the account's name.
    func saved(_ id: AccountID) throws -> String? {
        try mac.items.items[Bench.item(id)].map { Bench.text(try StoredTokenCoder.decode($0).accessToken) }
    }

    /// The access token that the account's card is read with: the one of the request that a Refresh sends now.
    func readWith(_ id: AccountID) async -> String? {
        store.attend(id, .manual)
        await store.loops[id]?.asking?.task.value
        let sent = network.sent(to: .anthropicUsage).last?.value(forHTTPHeaderField: "Authorization")
        return sent.map { $0.replacing("Bearer ", with: "") }
    }

    /// The grants that the provider was asked to end, by their refresh tokens.
    func ended() async -> Set<String> {
        Set(await mac.revocations.revoked)
    }

    /// The accounts and the readings that the store holds once the app has quit.
    func onDisk() async throws -> (accounts: [Account], readings: [SentReading]) {
        let reader = try Recorder(readingOnly: mac.file)
        defer { try? reader.close() }
        let readings = try await reader.readings().first ?? []
        return switch StoredAccounts(try await reader.accounts()) {
        case .missing: ([], readings)
        case .loaded(let accounts): (accounts, readings)
        case .unreadable: throw AccountCatalogTests.NotHeld()
        }
    }

    // MARK: - Waiting

    struct NeverCame: Error { let what: String }

    /// Returns once it holds, and throws when it does not in ten seconds, which only a broken test or app reaches.
    func until(_ what: String, _ holds: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(10)
        while !holds() {
            guard ContinuousClock.now < end else { throw NeverCame(what: what) }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    /// Returns once the provider has been asked `count` times whose account a sign-in is.
    func asked(_ count: Int = 1) async throws {
        try await until("the provider was asked \(count) times") { provider.asked >= count }
    }

    /// Returns once the provider has been asked whose the sign-in with this access token is, and says which question it was.
    @discardableResult
    func asked(about token: String) async throws -> Int {
        try await until("the provider was asked about \(token)") { provider.askedAbout.contains(token) }
        return try #require(provider.askedAbout.firstIndex(of: token))
    }

    /// Returns once the app is at rest, so that nothing a cancelled attempt still does comes after what the test reads: the
    /// step, the list, the Keychain and the provider's questions have stood still for twenty looks in a row, with every
    /// write kept.
    func settled() async {
        struct Seen: Equatable {
            let step: AccountFlowPhase?
            let accounts: [Account]
            let items: [CredentialReference: Data]
            let revoked: [String]
            let asked: Int
        }
        var (last, still): (Seen?, Int) = (nil, 0)
        while still < 20 {
            await store.history?.settled()
            await catalog.drainPendingCommits()
            let now = await Seen(step: coordinator.activeFlow, accounts: catalog.accounts, items: mac.items.items,
                                 revoked: mac.revocations.revoked, asked: provider.asked)
            still = now == last ? still + 1 : 0
            last = now
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}
