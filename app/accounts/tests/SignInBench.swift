import Foundation
import Kit
import OSLog
@testable import QotaFolioKit
import Store
import Synchronization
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
        let revocations = Revocations()
        let signIns = ScriptedSignIns()

        var file: URL { folder.appending(path: "history.sqlite") }

        init(items: InMemoryItemStore) throws {
            folder = FileManager.default.temporaryDirectory.appending(path: "sign-in-\(UUID().uuidString)")
            self.items = items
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
                     patience: Duration = .seconds(600)) async throws {
        let mac = try Mac(items: InMemoryItemStore(seeding: signIns))
        let recorder = try Recorder(file: mac.file)
        if !accounts.isEmpty { try await recorder.setAccounts(accounts) }
        for reading in readings {
            try await recorder.record(Asking(account: reading.account, at: reading.at, trigger: .scheduled, took: .seconds(2),
                                             outcome: .reading(reading)), answer: nil)
        }
        try recorder.close()
        try await self.init(mac: mac, patience: patience)
    }

    /// One launch, in the order of `ProductionAppRuntime`: the list, the sweep of the Keychain, the polling, and then the
    /// coordinator.
    private init(mac: Mac, patience: Duration) async throws {
        self.mac = mac
        recorder = try Recorder(file: mac.file)
        catalog = AccountCatalog(recorder: recorder)
        await catalog.load()

        let transport = ProviderEndpointGuard(underlying: network, log: Unheard())
        vault = QotaFolioTokenVault(itemStore: mac.items, transport: transport, now: { Polls.moment }, sink: catalog, log: nil,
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

        coordinator = AccountLifecycleCoordinator(
            catalog: catalog, store: store, vault: vault, makeSignInFlow: { [signIns = mac.signIns] _ in signIns.next() },
            browser: PrintingBrowser(say: { _ in }), monotonic: clock, log: Unheard(),
            makeIdentitySource: { [provider] _ in provider }, providerIdentityDeadline: patience)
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
        #expect(coordinator.submitAdd(name: name, provider: .anthropic) == nil)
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
        coordinator.cancelActiveFlow(.escape)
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

    /// The grants that are still good at the provider and that nothing on this Mac can end: handed over by a sign-in, and
    /// neither kept in the Keychain nor revoked.
    func lost() async throws -> Set<String> {
        let kept = try mac.items.items.values.map { Bench.text(try StoredTokenCoder.decode($0).refreshToken) }
        let granted = mac.signIns.granted
        return await granted.subtracting(kept).subtracting(mac.revocations.revoked)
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

/// The provider, asked whose account a sign-in is. Each question waits until the test answers it, or until the app gives
/// it up, as a request ends when its task is cancelled.
final class AskedProvider: ProviderIdentityFetching {
    struct CouldNotSay: Error {}

    let provider: Provider = .anthropic
    private let questions = Mutex<[(token: String, answers: AsyncStream<Account.ProviderIdentity?>.Continuation)]>([])

    var asked: Int { questions.withLock { $0.count } }

    /// The access token of each sign-in it was asked about, in the order the questions came.
    var askedAbout: [String] { questions.withLock { $0.map(\.token) } }

    /// Answers a question, counted from 0 in the order they came. An answer of nil is a provider that could not say.
    func answer(_ identity: Account.ProviderIdentity?, question: Int = 0) {
        let question = questions.withLock { $0[question].answers }
        question.yield(identity)
        question.finish()
    }

    func fetchIdentity(token: ValidAccessToken) async throws -> Account.ProviderIdentity {
        let (answers, question) = AsyncStream.makeStream(of: Account.ProviderIdentity?.self)
        let token = Bench.text(token.accessToken)
        questions.withLock { $0.append((token, question)) }
        for await answer in answers {
            guard let answer else { throw CouldNotSay() }
            return answer
        }
        throw CancellationError()
    }
}

/// One attempt's sign-in as the test writes it. It reports its phases, waits until the test lets it go when it is told to
/// wait, and then hands over a grant or fails. It does not notice a cancellation: a provider's answer that is already on
/// its way does not either.
///
/// It can report phases once more after it is let go, as an attempt does that has not yet heard that it was cancelled. It
/// calls `onReport` after each report in the same step on the main actor, so a test reads there what the report left.
final class ScriptedSignIn: OAuthTokenAcquirer {
    let provider: Provider = .anthropic
    private let phases: [AccountFlowPhase]
    private let late: [AccountFlowPhase]
    private let onReport: @MainActor @Sendable () -> Void
    private let ends: Result<OAuthTokenSet, OAuthLoginError>
    private let gate: Mutex<(isOpen: Bool, waiting: CheckedContinuation<Void, Never>?)>
    private let hasEnded = Mutex(false)

    private init(phases: [AccountFlowPhase], waits: Bool, late: [AccountFlowPhase] = [],
                 onReport: @escaping @MainActor @Sendable () -> Void = {}, ends: Result<OAuthTokenSet, OAuthLoginError>) {
        (self.phases, self.late, self.onReport, self.ends) = (phases, late, onReport, ends)
        gate = Mutex((!waits, nil))
    }

    /// A sign-in that hands over the grant of `name`, whose tokens are `access-<name>` and `refresh-<name>`.
    static func granting(_ name: String, phases: [AccountFlowPhase] = [.exchanging], waits: Bool = false, late: [AccountFlowPhase] = [],
                         onReport: @escaping @MainActor @Sendable () -> Void = {}) -> ScriptedSignIn {
        ScriptedSignIn(phases: phases, waits: waits, late: late, onReport: onReport, ends: .success(OAuthTokenSet(
            provider: .anthropic, accessToken: SecretString("access-\(name)"), refreshToken: SecretString("refresh-\(name)"),
            expiresAt: Polls.moment + 28_800, account: nil)))
    }

    static func failing(_ error: OAuthLoginError) -> ScriptedSignIn {
        ScriptedSignIn(phases: [], waits: false, ends: .failure(error))
    }

    /// The refresh token of the grant, once it has handed it over.
    var granted: String? {
        hasEnded.withLock { $0 } ? try? Bench.text(ends.get().refreshToken) : nil
    }

    func letGo() {
        let waiting = gate.withLock { gate in
            gate.isOpen = true
            defer { gate.waiting = nil }
            return gate.waiting
        }
        waiting?.resume()
    }

    func acquireTokens(report: @MainActor @Sendable @escaping (AccountFlowPhase) -> Void) async throws -> OAuthTokenSet {
        for phase in phases { await say(phase, to: report) }
        await withCheckedContinuation { waiting in
            let isOpen = gate.withLock { gate in
                if !gate.isOpen { gate.waiting = waiting }
                return gate.isOpen
            }
            if isOpen { waiting.resume() }
        }
        for phase in late { await say(phase, to: report) }
        hasEnded.withLock { $0 = true }
        return try ends.get()
    }

    @MainActor private func say(_ phase: AccountFlowPhase, to report: @MainActor @Sendable (AccountFlowPhase) -> Void) {
        report(phase)
        onReport()
    }
}

/// The sign-ins the coordinator gets, one for each attempt, in the order the test wrote them. An attempt that the test did
/// not write fails the test.
final class ScriptedSignIns: Sendable {
    private let state = Mutex<(coming: [ScriptedSignIn], begun: [ScriptedSignIn])>(([], []))

    func append(_ signIn: ScriptedSignIn) {
        state.withLock { $0.coming.append(signIn) }
    }

    func next() -> ScriptedSignIn {
        let signIn = state.withLock { state -> ScriptedSignIn? in
            guard !state.coming.isEmpty else { return nil }
            state.begun.append(state.coming.removeFirst())
            return state.begun.last
        }
        guard let signIn else {
            Issue.record("An attempt began that the test did not write.")
            return .failing(.exchangeFailed)
        }
        return signIn
    }

    /// The refresh token of each grant handed over so far.
    var granted: Set<String> { Set(state.withLock { $0.begun }.compactMap(\.granted)) }
}

/// The monotonic clock, which stands where the test moves it.
final class MovedClock: MonotonicClock {
    private let instant = Mutex(ContinuousClock.now)

    var now: ContinuousClock.Instant { instant.withLock { $0 } }

    func advance(by duration: Duration) {
        instant.withLock { $0 += duration }
    }

    /// The coordinator reads the clock and never sleeps on it.
    func sleep(until deadline: ContinuousClock.Instant) async throws {
        Issue.record("The coordinator slept on the bench's clock, which does not wake a sleeper.")
        throw CancellationError()
    }
}
