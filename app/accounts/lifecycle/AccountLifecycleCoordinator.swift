import Foundation
import Kit
import Observation

/// The step of signing in that is on screen, and every press that adds an account, signs one in again or removes one.
///
/// One sign-in goes at a time. A press here is answered at once, and the work goes to the parts beside this file:
/// `SignInAttempts` takes a sign-in from the provider to the row in the list, `SignInIdentities` says whose account it is,
/// and `AccountRemovals` takes an account and its sign-in away. The quit is here too, because it closes these presses before
/// it waits for what the parts have under way.
@MainActor @Observable
public final class AccountLifecycleCoordinator: AddFlowPresenting {
    /// What the step on screen is a step of.
    private enum Flow {
        /// An add before Continue.
        case naming
        /// An add after it. Its request names the place that the list holds for the account.
        case adding(name: String, CredentialStoreRequest)
        case reconnecting(CredentialStoreRequest)

        var request: CredentialStoreRequest? {
            switch self {
            case .naming: nil
            case .adding(_, let request), .reconnecting(let request): request
            }
        }
    }

    private var flow: Flow?
    public private(set) var activeFlow: AccountFlowPhase?
    public var activeFlowProvider: Provider? { flow?.request?.provider }
    public private(set) var pendingConnectedAnnouncement: AccountID?

    /// Why the naming step is back on screen after a Continue that could not start a sign-in. Without it he sees his own
    /// half-filled form again, and nothing said.
    public private(set) var addFlowRefusal: AddFlowRefusal?

    private let catalog: any AccountCataloging
    private let vault: QotaFolioTokenVault
    private let browser: any BrowserOpening
    private let monotonic: any MonotonicClock
    private let identities: SignInIdentities
    private let removals: AccountRemovals
    private let attempts: SignInAttempts

    /// The sign-in page on its way back to the front of the browser. A second press does nothing until it is there.
    @ObservationIgnored private var reopening: Task<Void, Never>?
    /// Set once, by the quit, and never cleared, because the process is on its way out. Uninstall does not set it. The quit
    /// takes the step off the screen with it, unless a sign-in is being saved, so a press that needs a step of its own to
    /// be on screen does not ask.
    @ObservationIgnored private var accountChangesAreClosed = false

    /// - Parameters:
    ///   - makeSignInFlow: a new sign-in flow of a provider, for one attempt.
    ///   - makeIdentitySource: where a provider is asked whose account a sign-in is.
    ///   - removed: what still names a removed account.
    ///   - providerIdentityDeadline: how long a sign-in waits for that answer. An account whose identity nobody knows works
    ///     normally, so a request that hangs may not hold a sign-in up for long. Ten seconds is far past a healthy round trip
    ///     on a connection that has just brought a grant, and far short of the transport's own minute.
    public init(
        catalog: any AccountCataloging,
        store: any AccountsStoring,
        vault: QotaFolioTokenVault,
        removed: RemovedAccounts,
        makeSignInFlow: @escaping @Sendable (Provider) -> any OAuthTokenAcquirer,
        browser: any BrowserOpening,
        monotonic: any MonotonicClock,
        log: any RedactingLog,
        makeIdentitySource: @escaping @Sendable (Provider) -> any ProviderIdentityFetching,
        providerIdentityDeadline: Duration = .seconds(10)
    ) {
        self.catalog = catalog
        self.vault = vault
        self.browser = browser
        self.monotonic = monotonic
        identities = SignInIdentities(catalog: catalog, store: store, vault: vault, makeSource: makeIdentitySource,
                                      patience: providerIdentityDeadline)
        removals = AccountRemovals(catalog: catalog, store: store, vault: vault, removed: removed)
        attempts = SignInAttempts(catalog: catalog, store: store, vault: vault, makeSignInFlow: makeSignInFlow,
                                  identities: identities, removals: removals, log: log)
    }

    /// Asks the provider again for each account whose identity is in doubt, in the background. The launch calls it, so a
    /// sign-in whose identity could not be told is settled at the next launch. An add and a reconnect ask too.
    public func askIdentitiesInDoubt() {
        identities.askAboutDoubts()
    }

    /// Finishes, in the background, the removals that an earlier run of the app did not. The launch calls it, once the list is
    /// read and the Keychain is swept.
    public func finishRemovals() {
        removals.finishRemovals()
    }

    public func consumeConnectedAnnouncement() -> AccountID? {
        defer { pendingConnectedAnnouncement = nil }
        return pendingConnectedAnnouncement
    }

    // MARK: - The presses

    public func beginAddFlow() {
        guard !accountChangesAreClosed, activeFlow == nil else { return }
        identities.askAboutUnknowns()
        flow = .naming
        activeFlow = .naming
    }

    public func submitAdd(name: String, provider: Provider) -> AddFlowRefusal? {
        // Continue is on the naming step alone, and dimmed while the name is empty. A press meets the first of these only in
        // the instant after the quit took the step away, and then there is no step to put an answer on.
        guard activeFlow == .naming else { return nil }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return startAdding(name, provider)
    }

    public func beginReauth(_ id: AccountID) -> AccountReconnectRefusal? {
        guard !accountChangesAreClosed else { return .accountChangesAreClosed }
        guard activeFlow == nil else { return .anotherAccountFlowIsOpen }
        guard catalog.loadState != .unreadable else { return .accountListUnreadable }
        guard let account = catalog.accounts.first(where: { $0.id == id }) else { return .accountIsNoLongerListed }
        identities.askAboutUnknowns()
        let request = CredentialStoreRequest(accountID: id, provider: account.provider, purpose: .reauthenticate)
        flow = .reconnecting(request)
        startAttempt(request)
        return nil
    }

    /// Ends the flow without an account. Until the sign-in is being saved, a cancel leaves nothing on this Mac, and the
    /// grant that the provider gave is dropped, or ended there when `SignInIdentities.mayEnd` says so. "Saving sign-in…" is
    /// the write alone and offers no Cancel, and a cancel that comes there all the same, from Escape or a quit, changes
    /// nothing: the write and the row belong together.
    public func cancelActiveFlow() {
        guard activeFlow != .storing else { return }
        endFlow()
    }

    public func acknowledgeFailure() {
        guard let activeFlow else { return }
        guard case .failed = activeFlow else {
            assertionFailure("A live account flow cannot be acknowledged as a failure.")
            return
        }
        endFlow()
    }

    public func retryActiveFlow() {
        guard !accountChangesAreClosed, case .failed(let failure) = activeFlow, mayRetry(failure) else { return }
        switch flow {
        case .adding(let name, let request):
            // Every place in the list may be taken by now, and the naming step says so. When the list cannot be read the
            // step leaves the screen instead, and the panel under it says that.
            if startAdding(name, request.provider) == .accountListUnreadable { endFlow() }
        case .reconnecting(let request):
            guard catalog.accounts.contains(where: { $0.id == request.accountID }) else { return endFlow() }
            startAttempt(request)
        case .naming, nil:
            return
        }
    }

    public func requestNewDeviceCode() {
        switch activeFlow {
        case .awaitingDeviceCode:
            // The new attempt has the account's place in the vault at once, so it waits for nothing of the old one.
            guard let request = flow?.request else { return }
            startAttempt(request)
        case .failed(.signIn(.deadlineExpired)):
            retryActiveFlow()
        default:
            return
        }
    }

    public func reopenAuthorizationBrowser() {
        guard case .waitingInBrowser(let page) = activeFlow, reopening == nil else { return }
        reopening = Task { [browser, weak self] in
            _ = await browser.open(page)
            // A cancelled one belongs to a flow that is over, and the flow after it may have one of its own.
            if !Task.isCancelled { self?.reopening = nil }
        }
    }

    public func removeAccount(_ id: AccountID) -> AccountRemovalRefusal? {
        guard !accountChangesAreClosed else { return .accountChangesAreClosed }
        guard catalog.loadState != .unreadable else { return .accountListUnreadable }
        guard let account = catalog.accounts.first(where: { $0.id == id }) else { return .accountAlreadyRemoved }
        // Its reconnect is over at any step. The vault refuses one that is being saved, or the removal deletes it.
        if case .reconnecting(let request) = flow, request.accountID == id { endFlow() }
        return removals.remove(account) ? nil : .removalWasNotApplied
    }

    // MARK: - The quit

    /// Closes account changes for good, and waits, for two seconds at most, for the sign-ins and the removals under way.
    ///
    /// A sign-in that is being saved ends as it would have: written, with its row in the list, so the account is there when
    /// the app opens again. Any other is cancelled, and the wait is for the end of a grant that is being ended. A removal
    /// pressed a moment before Command-Q finishes, instead of leaving a sign-in on a Mac whose owner may never open the app
    /// again.
    ///
    /// Nothing here can refuse the quit. What did not end in time is at worst a sign-in with no account, which the next
    /// launch's sweep deletes, a removed account's history or a file that still names the account, which the next launch
    /// takes away, and a grant that stays good at the provider.
    public func beginOrdinaryShutdown() async {
        accountChangesAreClosed = true
        identities.stopAsking()
        cancelActiveFlow()
        _ = await awaitWithinTerminationDeadline(TERMINATION_DRAIN_TIMEOUT) { [attempts, removals, vault] in
            // The attempts first, because one that the list could not take leaves a removal.
            await attempts.finish()
            await removals.finish()
            await vault.awaitEndings()
        }
    }

    // MARK: - The step

    /// Takes a place in the list and starts the sign-in, or puts the naming step back with the reason. The step keeps the
    /// name he typed for as long as it is on screen, so a refusal does not cost him his typing.
    private func startAdding(_ name: String, _ provider: Provider) -> AddFlowRefusal? {
        do {
            let place = try catalog.reserveAddSlot(name: name, provider: provider)
            let request = CredentialStoreRequest(accountID: place, provider: provider, purpose: .add)
            addFlowRefusal = nil
            flow = .adding(name: name, request)
            startAttempt(request)
            return nil
        } catch AccountCatalogError.accountLimitReached {
            return refuseAdd(.accountLimitReached)
        } catch {
            return refuseAdd(.accountListUnreadable)
        }
    }

    private func refuseAdd(_ refusal: AddFlowRefusal) -> AddFlowRefusal {
        flow = .naming
        activeFlow = .naming
        addFlowRefusal = refusal
        return refusal
    }

    private func startAttempt(_ request: CredentialStoreRequest) {
        activeFlow = .starting
        attempts.begin(request) { [weak self] step in
            self?.activeFlow = step
        } ends: { [weak self] end in
            self?.attemptEnded(end)
        }
    }

    private func attemptEnded(_ end: SignInAttempts.End) {
        switch end {
        case .connected(let account):
            pendingConnectedAnnouncement = account
            endFlow()
        case .failed(let failure):
            releasePlace()
            activeFlow = .failed(failure)
        case .withNothingToSay:
            endFlow()
        }
    }

    /// Takes the step off the screen, and cancels the attempt behind it when one is under way.
    private func endFlow() {
        attempts.cancel()
        releasePlace()
        reopening?.cancel()
        reopening = nil
        flow = nil
        activeFlow = nil
        addFlowRefusal = nil
    }

    /// Gives back the place that an add holds in the list. It does nothing for one that has its row or was given back.
    private func releasePlace() {
        if case .adding(_, let request) = flow { catalog.releaseReservation(request.accountID) }
    }

    /// Whether a failed sign-in may be tried again now. The step dims Try again until the same instant, read off the same
    /// failure.
    private func mayRetry(_ failure: AccountFlowFailure) -> Bool {
        guard case .signIn(.startFailed(.rateLimited(let retryAt?))) = failure else { return true }
        return monotonic.now >= retryAt
    }
}
