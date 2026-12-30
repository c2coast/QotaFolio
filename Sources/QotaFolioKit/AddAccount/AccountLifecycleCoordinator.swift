import Foundation
import Kit
import Observation

@MainActor @Observable
public final class AccountLifecycleCoordinator: AddFlowPresenting {
    private struct FlowContext {
        let purpose: CredentialStorePurpose
        var provider: Provider?
        var accountID: AccountID?
        var name: String?
        var reservationHeld: Bool
    }

    /// One attempt's phase channel.
    ///
    /// `report` applies the phase inline, on the main actor, before it returns. The vault and the
    /// acquirers are already `async` and call it as `await report(...)`, so the state that
    /// describes a phase is in place before the code that reported it takes its next step. That is
    /// what `@MainActor` on the closure type buys, and it is why phases are not queued: a queue
    /// puts one hop between the report and the state, with no ordering guarantee across hops, so a
    /// phase can be observed late or out of order relative to the thing it describes.
    private struct Channel {
        let id: UInt64
        let report: @MainActor @Sendable (AccountFlowPhase) -> Void
    }

    // The phase as the provider produced it. `.rateLimited` carries the provider's own absolute deadline, so the
    // phase is handed to the view unchanged — there is nothing to re-anchor and nothing that can drift.
    public private(set) var activeFlow: AccountFlowPhase?
    public private(set) var activeFlowProvider: Provider?
    public private(set) var pendingConnectedAnnouncement: AccountID?

    /// Why the naming step is back on screen after a Continue that could not start a flow.
    ///
    /// Without it the user's own half-filled form reappears, with the provider they picked
    /// unpicked, and nothing said. Set only where a start is refused and the flow survives; every
    /// other path either starts or ends, and both of those are visible.
    public private(set) var addFlowRefusal: AddFlowRefusal?

    @ObservationIgnored private let catalog: any AccountCataloging
    @ObservationIgnored private let store: any AccountsStoring
    @ObservationIgnored private let vault: QotaFolioTokenVault
    /// A new sign-in flow of a provider, for one attempt.
    @ObservationIgnored private let makeSignInFlow: @Sendable (Provider) -> any OAuthTokenAcquirer
    @ObservationIgnored private let browser: any BrowserOpening
    @ObservationIgnored private let monotonic: any MonotonicClock
    @ObservationIgnored private let log: any RedactingLog
    /// Where "whose account is this grant?" is answered, per provider.
    @ObservationIgnored private let makeIdentitySource: @Sendable (Provider) -> any ProviderIdentityFetching
    /// How long a sign-in waits for the provider to say whose account it is.
    ///
    /// The answer is a courtesy — an account whose identity nobody knows works normally — so a
    /// request that stops answering must not be able to hold a sign-in up for long. Ten
    /// seconds is far past a healthy round trip on a connection that has just completed an OAuth
    /// exchange, and far short of the transport's own minute.
    @ObservationIgnored private let providerIdentityDeadline: Duration

    @ObservationIgnored private var context: FlowContext?
    /// Each attempt that has not ended, by its number. The one of `attempt` is the flow's. The others were cancelled and have
    /// a grant to end, or have not yet heard of it, and the quit waits for them too.
    @ObservationIgnored private var attempts: [UInt64: Task<Void, Never>] = [:]
    /// The attempt whose channel may still deliver a phase.
    ///
    /// Set when the channel opens and cleared when it closes, so a report that arrives from a
    /// straggling acquirer task after finalisation has begun is dropped rather than applied on top
    /// of the state finalisation just wrote.
    @ObservationIgnored private var openPhaseChannel: UInt64?
    @ObservationIgnored private var attempt: UInt64 = 0
    @ObservationIgnored private var browserOpenTask: Task<Void, Never>?
    @ObservationIgnored private var browserOpenTaskIdentifier: UUID?
    @ObservationIgnored private var removalTasks: [UUID: Task<Void, Never>] = [:]
    /// The sign-ins that the Keychain would not delete, and whether each one's grant ends at the provider with it.
    @ObservationIgnored private var pendingCredentialDeletions: [AccountID: Bool] = [:]
    @ObservationIgnored private var identityBackfillTask: Task<Void, Never>?
    /// The sign-in that each account got from this coordinator last. An answer about whose account a row is counts only for
    /// the sign-in it was asked with, and this says whether another has come since.
    @ObservationIgnored private var lastSignIn: [AccountID: CredentialRevision] = [:]
    /// Set once, by the quit, and never cleared: the process is on its way out.
    ///
    /// Nothing else closes account changes. An uninstall stops polling and deletes, and the app
    /// quits behind it.
    @ObservationIgnored private var accountChangesAreClosedForQuit = false

    public init(
        catalog: any AccountCataloging,
        store: any AccountsStoring,
        vault: QotaFolioTokenVault,
        makeSignInFlow: @escaping @Sendable (Provider) -> any OAuthTokenAcquirer,
        browser: any BrowserOpening,
        monotonic: any MonotonicClock,
        log: any RedactingLog,
        makeIdentitySource: @escaping @Sendable (Provider) -> any ProviderIdentityFetching,
        providerIdentityDeadline: Duration = .seconds(10)
    ) {
        self.catalog = catalog
        self.store = store
        self.vault = vault
        self.makeSignInFlow = makeSignInFlow
        self.browser = browser
        self.monotonic = monotonic
        self.log = log
        self.makeIdentitySource = makeIdentitySource
        self.providerIdentityDeadline = providerIdentityDeadline
    }

    public func consumeConnectedAnnouncement() -> AccountID? {
        defer { pendingConnectedAnnouncement = nil }
        return pendingConnectedAnnouncement
    }

    public func beginAddFlow() {
        guard accountChangesAreOpen else { return }
        clearNonrenderableCancelledFlowIfNeeded()
        guard activeFlow == nil else { return }

        beginProviderIdentityBackfill(ProviderIdentityEnrollment.awaitingIdentity(in: catalog.accounts))
        addFlowRefusal = nil

        context = FlowContext(
            purpose: .add,
            provider: nil,
            accountID: nil,
            name: nil,
            reservationHeld: false
        )
        activeFlowProvider = nil
        setPhase(.naming)
    }

    /// Starts adding an account, or says why it did not.
    ///
    /// It answers for the reason `removeAccount` and `beginReauth` answer: the answer is what the
    /// naming step announces, and under warnings-as-errors a caller cannot drop it, so a further
    /// guard cannot be added here without a case and a sentence. `addFlowRefusal` stays — it is
    /// the observable the step draws its caption from, and it outlives the press.
    public func submitAdd(name: String, provider: Provider) -> AddFlowRefusal? {
        guard accountChangesAreOpen else {
            return refuseAddSubmission(.accountChangesAreClosed)
        }
        // Neither of the next two is reachable from the only control that reaches this. Continue
        // exists on the naming step of an add and nowhere else, and it is disabled while the name
        // is empty. An answer here would be a sentence announced to a user who pressed nothing.
        guard case .some(.naming) = activeFlow, context?.purpose == .add else { return nil }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }

        addFlowRefusal = nil

        context?.name = trimmedName
        context?.provider = provider
        activeFlowProvider = provider

        do {
            let pendingID = try catalog.reserveAddSlot(
                name: trimmedName,
                provider: provider
            )
            context?.accountID = pendingID
            context?.reservationHeld = true
        } catch AccountCatalogError.accountLimitReached {
            return refuseAddSubmission(.accountLimitReached)
        } catch AccountCatalogError.catalogUnreadable {
            return refuseAddSubmission(.accountListUnreadable)
        } catch {
            return refuseAddSubmission(.accountCouldNotBeReserved)
        }

        setPhase(.starting)
        startAttempt()
        return nil
    }

    /// Signs one account in again, or says why it did not.
    ///
    /// Each refusal answers with its cause, so the card can say why instead of keeping its
    /// "Sign in required" well and a button that changes nothing. This is the control a user
    /// presses only because something has already gone wrong, so a dead button confirms the app
    /// is broken.
    ///
    /// Four answers for four guards. See `AccountReconnectRefusal`.
    public func beginReauth(_ id: AccountID) -> AccountReconnectRefusal? {
        guard accountChangesAreOpen else {
            return .accountChangesAreClosed
        }
        clearNonrenderableCancelledFlowIfNeeded()
        guard activeFlow == nil else { return .anotherAccountFlowIsOpen }
        guard catalog.loadState != .unreadable else { return .accountListUnreadable }
        guard let account = catalog.accounts.first(where: { $0.id == id }) else {
            return .accountIsNoLongerListed
        }
        beginProviderIdentityBackfill(ProviderIdentityEnrollment.awaitingIdentity(in: catalog.accounts))
        context = FlowContext(
            purpose: .reauthenticate,
            provider: account.provider,
            accountID: id,
            name: nil,
            reservationHeld: false
        )
        activeFlowProvider = account.provider
        setPhase(.starting)
        startAttempt()
        return nil
    }

    /// Ends the flow without an account. Until the sign-in is being saved, a cancel leaves nothing on this Mac, and the
    /// grant that the provider gave is dropped, or ended there when `mayEnd` says so. "Saving sign-in…" is the write alone
    /// and offers no Cancel, and a cancel that comes there all the same, from Escape or a quit, changes nothing: the write
    /// and the row belong together.
    public func cancelActiveFlow(_ reason: FlowDismissalReason) {
        guard activeFlow != .storing else { return }
        switch reason {
        case .userCancel, .escape, .quit: endFlow()
        }
    }

    private func endFlow() {
        guard activeFlow != nil else { return }
        attempts[attempt]?.cancel()
        releaseReservationIfNeeded()
        clearFlow()
    }

    public func acknowledgeFailure() {
        guard let phase = activeFlow else { return }
        guard case .failed = phase else {
            assertionFailure("A live account flow cannot be acknowledged as a failure.")
            return
        }
        clearFlow()
    }

    public func retryActiveFlow() {
        guard case .some(.failed) = activeFlow,
              accountChangesAreOpen,
              retryIsAllowedNow() else {
            return
        }
        restartTerminalFlow()
    }

    public func requestNewDeviceCode() {
        guard let provider = activeFlowProvider, ProviderSignIn.of(provider).steps == .deviceCode,
              accountChangesAreOpen,
              retryIsAllowedNow() else {
            return
        }

        switch activeFlow {
        case .some(.awaitingDeviceCode):
            // The new attempt has the account's place in the vault at once, so it waits for nothing of the old one.
            attempts[attempt]?.cancel()
            browserOpenTask?.cancel()
            setPhase(.starting)
            startAttempt()
        case .some(.failed(.deadlineExpired)),
             .some(.failed(.startFailed)):
            restartTerminalFlow()
        default:
            return
        }
    }

    public func reopenAuthorizationBrowser() {
        guard accountChangesAreOpen,
              let provider = activeFlowProvider, ProviderSignIn.of(provider).steps == .browser,
              case .some(.waitingInBrowser(let authorizationURL)) = activeFlow,
              browserOpenTask == nil else {
            return
        }

        let identifier = UUID()
        browserOpenTaskIdentifier = identifier
        let browser = self.browser
        browserOpenTask = Task { @MainActor [weak self] in
            _ = await browser.open(authorizationURL)
            self?.browserOpenDidFinish(identifier)
        }
    }

    /// Removes one account, or says why it did not.
    ///
    /// Each of the four refusals answers with its cause, so the panel does not close its
    /// confirmation and leave the row exactly where it was. One of the four is invisible from the
    /// panel: a quit that has already closed account changes, in which case Remove looks live and
    /// does nothing. See `AccountRemovalRefusal`.
    public func removeAccount(_ id: AccountID) -> AccountRemovalRefusal? {
        guard accountChangesAreOpen else {
            return .accountChangesAreClosed
        }
        guard catalog.loadState != .unreadable else { return .accountListUnreadable }
        guard catalog.accounts.contains(where: { $0.id == id }) else { return .accountAlreadyRemoved }
        if context?.purpose == .reauthenticate,
           context?.accountID == id {
            // Its reconnect is over at any step. One that is being saved is refused by the vault, or deleted below.
            endFlow()
        }

        catalog.remove(id)
        store.reconcile(accounts: catalog.accounts, reauthenticated: [:])

        guard !catalog.accounts.contains(where: { $0.id == id }) else {
            return .removalWasNotApplied
        }

        deleteSignIn(of: id, endsGrant: true)
        return nil
    }

    /// Deletes the sign-in of an account that is not in the list, in a task that the quit waits for. A delete that the
    /// Keychain refuses is tried once more at the quit.
    private func deleteSignIn(of id: AccountID, endsGrant: Bool) {
        let removalIdentifier = UUID()
        let vault = self.vault
        removalTasks[removalIdentifier] = Task { @MainActor [weak self] in
            var deleted = false
            defer {
                self?.removalDidFinish(
                    removalIdentifier,
                    accountID: id,
                    endsGrant: endsGrant,
                    deleted: deleted
                )
            }
            do {
                // The vault ends the grant at the provider on its way out, where the provider has a
                // way to end one. Nothing here waits on that answer or reads it: the row is already
                // gone from the list, and a network that will not answer never keeps a credential
                // on this Mac.
                try await vault.deleteTokens(for: id, endsGrant: endsGrant)
                deleted = true
            } catch {
                // Removal has no failure carrier by contract, and it does not need one: the
                // account's metadata is already gone. The identity is kept so the quit can try
                // the delete once more, and startup reconciliation sweeps whatever is left.
            }
        }
    }

    /// Closes account changes for good and waits, bounded, for the sign-ins and the deletions under way.
    ///
    /// The close is one-way, because this runs on the way out of the process. A sign-in that is being saved ends as it would
    /// have: written, with its row in the list, so the account is there when the app opens again. Any other is cancelled,
    /// and the wait is for the end of a grant that is being ended. A removal pressed a moment before Command-Q finishes
    /// removing, instead of leaving a credential behind on a Mac whose owner may never open the app again.
    ///
    /// Nothing here can refuse the quit. What did not end in time is at worst a Keychain item with no account row, which
    /// the next launch's reconciliation sweeps, and a grant that stays good at the provider.
    public func beginOrdinaryShutdown(
        timeout: Duration = TERMINATION_DRAIN_TIMEOUT
    ) async {
        accountChangesAreClosedForQuit = true
        identityBackfillTask?.cancel()
        cancelActiveFlow(.quit)

        let drain = Task { @MainActor [weak self, vault] in
            // The attempts first, because one that the list could not take leaves a deletion.
            for attempt in (self?.attempts ?? [:]).values { await attempt.value }
            for removal in (self?.removalTasks ?? [:]).values { await removal.value }
            await self?.retryPendingCredentialDeletions()
            await vault.awaitEndings()
        }
        _ = await awaitWithinTerminationDeadline(timeout, { await drain.value })
    }

    private func retryPendingCredentialDeletions() async {
        let pendingDeletions = pendingCredentialDeletions.sorted {
            $0.key.rawValue < $1.key.rawValue
        }
        for (accountID, endsGrant) in pendingDeletions {
            do {
                try await vault.deleteTokens(for: accountID, endsGrant: endsGrant)
                pendingCredentialDeletions[accountID] = nil
            } catch {
                // Still on the device. The account row is already gone, so what is left is an
                // orphan credential, and the next launch's reconciliation sweeps exactly those.
            }
        }
    }

    private func startAttempt() {
        guard let provider = context?.provider,
              let accountID = context?.accountID,
              let purpose = context?.purpose else {
            failBeforeTask(.storeFailed)
            return
        }

        let acquirer = makeSignInFlow(provider)
        guard acquirer.provider == provider else {
            failBeforeTask(.storeFailed)
            return
        }

        let request = CredentialStoreRequest(
            accountID: accountID,
            provider: provider,
            purpose: purpose
        )
        let channel = startChannel()
        attempts[channel.id] = Task { @MainActor [weak self] in
            await self?.drive(request, acquirer: acquirer, channel: channel)
            self?.attempts[channel.id] = nil
        }
    }

    /// A sign-in that is not kept, and what the person reads of it.
    private struct Refused: Error {
        let failure: AccountFlowFailure
    }

    /// Runs one attempt: the sign-in, whose account it is, the write and the row, in this order.
    ///
    /// The vault asks the second before it writes, so a sign-in that is refused, and a cancel while the provider is asked,
    /// leave what was there: no item, or the account's earlier sign-in.
    private func drive(
        _ request: CredentialStoreRequest,
        acquirer: any OAuthTokenAcquirer,
        channel: Channel
    ) async {
        do {
            var identity: Account.ProviderIdentity?
            let receipt = try await vault.performStore(
                request,
                using: acquirer,
                report: channel.report,
                admit: { token in
                    identity = try await whose(request.provider) { token }
                    if let failure = refusal(of: identity, for: request) { throw Refused(failure: failure) }
                },
                endsWhatIsNotKept: { mayEnd(identity, of: request.provider) }
            )
            finishConnected(receipt, identity: identity, channel: channel)
            if request.purpose == .add { await deleteUnlessListed(request.accountID, identity: identity, provider: request.provider) }
        } catch let refused as Refused {
            finishFailed(refused.failure, channel: channel)
        } catch let error as OAuthLoginError {
            finishFailed(mapLogin(error), channel: channel)
        } catch let error as TokenVaultError {
            finishFailed(mapVault(error), channel: channel)
        } catch is CancellationError {
            finishFailed(.cancelled, channel: channel)
        } catch {
#if DEBUG
            assertionFailure("performStore threw outside its closed error vocabulary: \(type(of: error))")
#endif
            log.emit(
                DiagEvent(
                    provider: nil,
                    operation: .performStore,
                    outcome: .contractViolation,
                    machineErrorCode: "performStore_unexpected_error_type"
                )
            )
            finishFailed(.storeFailed, channel: channel)
        }
    }

    /// Finalises a successful attempt in one synchronous segment with no suspension point.
    ///
    /// The guard and the segment are one atomic step because nothing between them can suspend.
    /// Phase delivery is inline, so there is no queue to drain: no gap opens between the check and
    /// the commit, and one `channel.id == attempt` check is enough.
    private func finishConnected(
        _ receipt: CredentialStoreReceipt,
        identity: Account.ProviderIdentity?,
        channel: Channel
    ) {
        guard channel.id == attempt else { return }
        closePhaseChannel(channel)
        guard let purpose = context?.purpose else {
            assertionFailure("A current account-flow terminal has no context.")
            return
        }

        do {
            switch purpose {
            case .add:
                try catalog.finalizeAdd(
                    receipt.accountID,
                    revision: receipt.revision
                )
            case .reauthenticate:
                catalog.markConnected(
                    receipt.accountID,
                    revision: receipt.revision
                )
            }
            // After the row exists, and before the lineage resets: the reconnect rule keeps the
            // history of the same account, forgets another's, and keeps it in doubt when the
            // provider did not answer. An account whose identity stayed unknown is a normal account.
            Reconnect.settle(receipt.accountID, signedIn: identity, catalog: catalog, store: store)
            context?.reservationHeld = false
            store.reconcile(
                accounts: catalog.accounts,
                reauthenticated: purpose == .reauthenticate
                    ? [receipt.accountID: receipt.revision]
                    : [:]
            )
            lastSignIn[receipt.accountID] = receipt.revision
            pendingConnectedAnnouncement = receipt.accountID
            clearFlow()
        } catch {
            releaseReservationIfNeeded()
            setPhase(.failed(.storeFailed))
        }
    }

    /// Deletes the sign-in of a new account that the list could not take: the list was already unreadable, or it took the
    /// row back out when the store could not keep it.
    private func deleteUnlessListed(_ id: AccountID, identity: Account.ProviderIdentity?, provider: Provider) async {
        await catalog.drainPendingCommits()
        guard catalog.loadState == .unreadable, !catalog.accounts.contains(where: { $0.id == id }) else { return }
        deleteSignIn(of: id, endsGrant: mayEnd(identity, of: provider))
    }

    /// Whether a grant that is not kept is ended at the provider: only when the provider said whose it is, and it cannot be
    /// a grant of an account in the list. Any other is dropped.
    private func mayEnd(_ identity: Account.ProviderIdentity?, of provider: Provider) -> Bool {
        !ProviderIdentityEnrollment.mayBeListed(identity, provider: provider, in: catalog.accounts)
    }

    private func finishFailed(
        _ failure: AccountFlowFailure,
        channel: Channel
    ) {
        guard channel.id == attempt else { return }
        closePhaseChannel(channel)
        releaseReservationIfNeeded()
        setPhase(.failed(failure))
    }

    /// Why a sign-in of this account is not kept, or nil when it is. An identity that nobody knows refuses nothing.
    private func refusal(of identity: Account.ProviderIdentity?, for request: CredentialStoreRequest) -> AccountFlowFailure? {
        guard let identity else { return nil }
        let collision = ProviderIdentityEnrollment.existingAccount(
            matching: identity, provider: request.provider, in: catalog.accounts, excluding: request.accountID)
        if let collision { return .alreadyConnected(accountName: collision.name) }
        // By the reconnect rule this sign-in would forget the account's history. A person who signs in again to an account
        // did not ask for that, so the account stays as it is.
        if request.purpose == .reauthenticate, let row = catalog.accounts.first(where: { $0.id == request.accountID }),
           Reconnect(kept: row.identity, signedIn: identity) == .forget {
            return .anotherAccount(accountName: row.name)
        }
        return nil
    }

    /// Asks the provider whose account a sign-in is, or gives nil when it did not say in time.
    ///
    /// The answer is what makes "you have already added this account" sayable, and it is a
    /// courtesy rather than a gate: every failure here returns nil and the sign-in goes through.
    /// Refusing an add because a profile request timed out would block a legitimate account over
    /// a network blip, and a row with no identity is a state the app already supports.
    ///
    /// The provider's sign-in answers it: with a GET to its profile address, or with no request at
    /// all where the grant already carries the account id.
    ///
    /// It throws `CancellationError`, and nothing else, as soon as the task that asks is cancelled. A cancelled sign-in
    /// then lets go of the vault's place for its account at once, and not when the provider answers.
    private func whose(
        _ provider: Provider,
        token: @escaping @Sendable () async throws -> ValidAccessToken
    ) async throws -> Account.ProviderIdentity? {
        let source = makeIdentitySource(provider)
        let deadline = providerIdentityDeadline
        let question = Task { try? await source.fetchIdentity(token: token()) }
        defer { question.cancel() }
        return try await joinFlight(Task {
            await awaitWithinTerminationDeadline(deadline) { await question.value } ?? nil
        })
    }

    /// Asks the provider again for each account whose identity is in doubt, in the background. The
    /// launch calls it, so a sign-in whose identity could not be told is settled at the next launch,
    /// not at the next add. Nothing waits for it.
    public func askIdentitiesInDoubt() {
        beginProviderIdentityBackfill(catalog.accounts.filter(\.identityInDoubt))
    }

    /// Asks the provider who each account awaiting its identity belongs to, in the background.
    ///
    /// Rows an update inherits carry no provider identity, and a row with no identity cannot take
    /// part in the duplicate check — so on the first add after an update the check would have
    /// nothing to compare against. A row in doubt is asked too, and its answer settles its history
    /// by the reconnect rule. This starts when a flow starts, which is many seconds before a
    /// grant comes back from a browser or a device code, so the answers are in place by the time
    /// they are read. Nothing waits for it.
    private func beginProviderIdentityBackfill(_ awaiting: [Account]) {
        guard identityBackfillTask == nil, !awaiting.isEmpty else { return }

        identityBackfillTask = Task { @MainActor [weak self] in
            for account in awaiting {
                guard let self else { return }
                let (vault, asked) = (self.vault, self.lastSignIn[account.id])
                let identity: Account.ProviderIdentity?
                do {
                    identity = try await self.whose(account.provider) { try await vault.getValidToken(accountID: account.id) }
                } catch {
                    break // The quit.
                }
                // An account signed in again meanwhile was settled by that sign-in, and this answer is about the one
                // before. The row is read again inside the rule, because it may have been removed.
                guard self.lastSignIn[account.id] == asked else { continue }
                Reconnect.settle(account.id, signedIn: identity, catalog: self.catalog, store: self.store)
            }
            self?.identityBackfillTask = nil
        }
    }

    private func mapLogin(_ error: OAuthLoginError) -> AccountFlowFailure {
        switch error {
        case .browserOpenFailed:
            .browserOpenFailed
        case .startFailed(let failure):
            .startFailed(failure)
        case .deadlineExpired:
            .deadlineExpired
        case .denied:
            .denied
        case .listenerUnavailable:
            .listenerUnavailable
        case .exchangeFailed:
            .exchangeFailed
        case .scopeNotGranted:
            .scopeNotGranted
        }
    }

    private func mapVault(_ error: TokenVaultError) -> AccountFlowFailure {
        switch error {
        case .providerMismatch:
            return .storeFailed
        case .accountRemoved:
            return .cancelled
        case .storageTemporarilyUnavailable:
            return .storageUnavailable
        case .temporarilyUnavailable,
             .credentialUnavailable,
             .credentialCorrupt,
             .reauthenticationRequired:
#if DEBUG
            assertionFailure("performStore threw a refresh-path-only TokenVaultError.")
#endif
            log.emit(
                DiagEvent(
                    provider: nil,
                    operation: .performStore,
                    outcome: .contractViolation,
                    machineErrorCode: "performStore_refresh_only_error"
                )
            )
            return .storeFailed
        }
    }

    private func startChannel() -> Channel {
        precondition(attempt != .max, "Account flow attempt identifier exhausted.")
        attempt += 1

        let mine = attempt
        openPhaseChannel = mine
        return Channel(
            id: mine,
            report: { [weak self] phase in
                self?.deliverPhase(phase, from: mine)
            }
        )
    }

    /// Applies one reported phase where it arrives.
    ///
    /// The identity check is the channel rather than the attempt because it answers both questions
    /// at once: whether this attempt is still the current one, and whether its channel is still
    /// open. A closed channel belongs to an attempt that has begun finalising, and a phase from it
    /// would land on top of the state finalisation is writing.
    private func deliverPhase(_ phase: AccountFlowPhase, from channelID: UInt64) {
        guard openPhaseChannel == channelID else { return }
        setPhase(phase)
    }

    private func closePhaseChannel(_ channel: Channel) {
        guard openPhaseChannel == channel.id else { return }
        openPhaseChannel = nil
    }

    /// Writes a reported phase into the live flow, except the one that is not a state.
    ///
    /// `.connected` is transient by declaration — see the case's own comment in `AuthFlow.swift`.
    /// It is reported like every other phase, and it is never left in `activeFlow`,
    /// because the finalize that follows it appends the row and sets the announcement, and those
    /// two together are the success signal. A `.connected` sitting in the flow would be a success
    /// step drawn over the account list it just added to.
    ///
    /// This is where that rule is enforced. Nothing downstream depends on it: the panel decides
    /// from what a phase renders, so a `.connected` that did reach `activeFlow` would leave every
    /// surface where it stood.
    private func setPhase(_ phase: AccountFlowPhase) {
        guard context != nil else { return }
        if case .connected = phase { return }

        activeFlow = phase
    }

    /// Puts the naming step back with a reason, instead of taking the form away.
    ///
    /// What the user supplied is theirs. The name they typed and the provider they picked live in
    /// the naming step's own state, and they last exactly as long as the step is on screen.
    /// `clearFlow()` takes the step off the screen, so clearing on a refusal would cost the user
    /// their typing and tell them nothing. Pressing Continue is not a mistake the user should have
    /// to pay for by typing it all again.
    ///
    /// Only the coordinator's record of an attempt that never started is unwound here. No slot
    /// was reserved on any of these paths, so there is no reservation to release.
    ///
    /// Returns the refusal it recorded, so the caller answers the press with the same value the
    /// step draws its caption from. Two writes of one fact could disagree; one value cannot.
    private func refuseAddSubmission(_ refusal: AddFlowRefusal) -> AddFlowRefusal {
        context?.provider = nil
        activeFlowProvider = nil
        setPhase(.naming)
        addFlowRefusal = refusal
        return refusal
    }

    private func clearFlow() {
        precondition(attempt != .max, "Account flow attempt identifier exhausted.")
        attempt += 1
        openPhaseChannel = nil
        browserOpenTask?.cancel()
        browserOpenTask = nil
        browserOpenTaskIdentifier = nil
        context = nil
        activeFlow = nil
        activeFlowProvider = nil
        addFlowRefusal = nil
    }

    private func releaseReservationIfNeeded() {
        guard context?.purpose == .add,
              context?.reservationHeld == true,
              let accountID = context?.accountID else {
            return
        }
        catalog.releaseReservation(accountID)
        context?.reservationHeld = false
        context?.accountID = nil
    }

    private func restartTerminalFlow() {
        guard let flowContext = context,
              let provider = flowContext.provider else {
            return
        }

        switch flowContext.purpose {
        case .add:
            guard let name = flowContext.name else {
                clearFlow()
                return
            }
            do {
                let pendingID = try catalog.reserveAddSlot(
                    name: name,
                    provider: provider
                )
                context?.accountID = pendingID
                context?.reservationHeld = true
            } catch AccountCatalogError.accountLimitReached {
                context?.provider = nil
                activeFlowProvider = nil
                setPhase(.naming)
                addFlowRefusal = .accountLimitReached
                return
            } catch {
                clearFlow()
                return
            }
        case .reauthenticate:
            guard let accountID = flowContext.accountID,
                  catalog.accounts.contains(where: {
                      $0.id == accountID && $0.provider == provider
                  }) else {
                clearFlow()
                return
            }
        }

        activeFlowProvider = provider
        setPhase(.starting)
        startAttempt()
    }

    // The gate the user sees and the gate this type enforces are the SAME instant, read off the same failure.
    // Nothing here mirrors the deadline, so the two cannot disagree and no code has to keep them in step.
    private func retryIsAllowedNow() -> Bool {
        guard case .some(.failed(.startFailed(.rateLimited(.some(let retryAt))))) = activeFlow else { return true }
        return monotonic.now >= retryAt
    }

    private func failBeforeTask(_ failure: AccountFlowFailure) {
        releaseReservationIfNeeded()
        setPhase(.failed(failure))
    }

    private func clearNonrenderableCancelledFlowIfNeeded() {
        if case .some(.failed(.cancelled)) = activeFlow {
            clearFlow()
        }
    }

    private func browserOpenDidFinish(_ identifier: UUID) {
        guard browserOpenTaskIdentifier == identifier else { return }
        browserOpenTask = nil
        browserOpenTaskIdentifier = nil
    }

    private func removalDidFinish(
        _ identifier: UUID,
        accountID: AccountID,
        endsGrant: Bool,
        deleted: Bool
    ) {
        removalTasks[identifier] = nil
        pendingCredentialDeletions[accountID] = deleted ? nil : endsGrant
    }

    private var accountChangesAreOpen: Bool { !accountChangesAreClosedForQuit }

    // Whether a dismissal acknowledges a terminal `.failed` is decided where the gesture still
    // exists: `MenuBarPanelController.hide(reason:)` knows why the panel is going, and
    // `panelDismissalAcknowledgesFailure` states which of the six reasons is the user saying they
    // are done. Panel visibility cannot answer it: opening Settings hides the panel, and the
    // system takes a `.transient` panel off screen by itself — Mission Control, a space change,
    // an occlusion — with no user gesture anywhere near it.
}
