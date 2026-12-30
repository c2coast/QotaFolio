import Foundation
import Kit

/// The attempts at a sign-in, each from the provider's flow to the row in the list: the sign-in, whose account it is, the
/// write into the Keychain and the row, in this order.
///
/// One attempt at a time is the one on screen, and only its steps and its end are told. An attempt that was cancelled may
/// take a while to notice, and may have a grant to end, so it stays under way here, silent, until it is over.
@MainActor
final class SignInAttempts {
    /// How the attempt on screen ended.
    enum End {
        /// The account has its row and its sign-in.
        case connected(AccountID)
        /// There is no account, and the step says why.
        case failed(AccountFlowFailure)
        /// There is no account and nothing to say of it: the provider's flow was cancelled, or the account's sign-in was
        /// deleted under it, as Uninstall does.
        case withNothingToSay
    }

    /// A sign-in that is not kept, and what the person reads of it.
    private struct Refused: Error {
        let failure: AccountFlowFailure
    }

    private let catalog: any AccountCataloging
    private let store: any AccountsStoring
    private let vault: QotaFolioTokenVault
    private let makeSignInFlow: @Sendable (Provider) -> any OAuthTokenAcquirer
    private let identities: SignInIdentities
    private let removals: AccountRemovals
    private let log: any RedactingLog

    /// The attempt on screen, until it ends or is cancelled.
    private var onScreen: UUID?
    private var underWay: [UUID: Task<Void, Never>] = [:]

    init(catalog: any AccountCataloging, store: any AccountsStoring, vault: QotaFolioTokenVault,
         makeSignInFlow: @escaping @Sendable (Provider) -> any OAuthTokenAcquirer,
         identities: SignInIdentities, removals: AccountRemovals, log: any RedactingLog) {
        self.catalog = catalog
        self.store = store
        self.vault = vault
        self.makeSignInFlow = makeSignInFlow
        self.identities = identities
        self.removals = removals
        self.log = log
    }

    /// Begins an attempt, in place of the one on screen when there is one. `shows` is told each step, before the code that
    /// reported it goes on, and `ends` is told once how the attempt ended. Neither is told anything after a cancel.
    func begin(_ request: CredentialStoreRequest, shows: @escaping @MainActor (AccountFlowPhase) -> Void,
               ends: @escaping @MainActor (End) -> Void) {
        cancel()
        let (attempt, signIn) = (UUID(), makeSignInFlow(request.provider))
        onScreen = attempt
        underWay[attempt] = Task {
            await run(attempt, request, through: signIn, shows: shows, ends: ends)
            underWay[attempt] = nil
        }
    }

    /// Cancels the attempt on screen.
    func cancel() {
        guard let attempt = onScreen else { return }
        onScreen = nil
        underWay[attempt]?.cancel()
    }

    /// Waits for every attempt under way, the cancelled ones too. For the quit, which owns the deadline.
    func finish() async {
        for attempt in underWay.values { await attempt.value }
    }

    /// The vault asks whose account the sign-in is before it writes, so a sign-in that is refused, and a cancel while the
    /// provider is asked, leave what was there: no item, or the account's earlier sign-in.
    private func run(_ attempt: UUID, _ request: CredentialStoreRequest, through signIn: any OAuthTokenAcquirer,
                     shows: @escaping @MainActor (AccountFlowPhase) -> Void, ends: @MainActor (End) -> Void) async {
        var identity: Account.ProviderIdentity?
        do {
            let receipt = try await vault.performStore(
                request,
                using: signIn,
                report: { [weak self] step in
                    // A sign-in flow may report once more after its attempt ended, and what is on screen then is not its.
                    if self?.onScreen == attempt { shows(step) }
                },
                admit: { [identities] token in
                    identity = try await identities.whose(request.provider) { token }
                    if let failure = identities.refusal(of: identity, for: request) { throw Refused(failure: failure) }
                },
                endsWhatIsNotKept: { [identities] in identities.mayEnd(identity, of: request.provider) }
            )
            if leavesScreen(attempt) { ends(writeRow(of: receipt, as: identity, request.purpose)) }
            if request.purpose == .add { await deleteUnlessListed(request, identity: identity) }
        } catch {
            let end = end(of: error)
            if leavesScreen(attempt) { ends(end) }
        }
    }

    /// Whether the attempt was the one on screen. It is no longer, so nothing it still reports is told.
    private func leavesScreen(_ attempt: UUID) -> Bool {
        guard onScreen == attempt else { return false }
        onScreen = nil
        return true
    }

    /// Writes the row of a sign-in that is in the Keychain. Nothing here suspends, so no cancel and no removal comes between
    /// the row, its identity and the polling's first asking.
    private func writeRow(of receipt: CredentialStoreReceipt, as identity: Account.ProviderIdentity?,
                          _ purpose: CredentialStorePurpose) -> End {
        let account = receipt.accountID
        switch purpose {
        case .add:
            do { try catalog.finalizeAdd(account, revision: receipt.revision) } catch { return .failed(.storeFailed) }
        case .reauthenticate:
            catalog.markConnected(account, revision: receipt.revision)
        }
        // Once the row exists, and before the polling starts the account afresh, because a history that is forgotten has to
        // go before a reading of the new sign-in comes.
        identities.settle(receipt, as: identity)
        store.reconcile(accounts: catalog.accounts, reauthenticated: purpose == .reauthenticate ? [account: receipt.revision] : [:])
        return .connected(account)
    }

    /// Deletes the sign-in of a new account that the list could not take: the list was already unreadable, or it took the
    /// row back out when the store could not keep it. An account that is gone from a list that reads was removed, and the
    /// removal deletes its sign-in.
    private func deleteUnlessListed(_ request: CredentialStoreRequest, identity: Account.ProviderIdentity?) async {
        await catalog.drainPendingCommits()
        guard catalog.loadState == .unreadable, !catalog.accounts.contains(where: { $0.id == request.accountID }) else { return }
        removals.deleteSignIn(of: request.accountID, endsGrant: identities.mayEnd(identity, of: request.provider))
    }

    // MARK: - What the person reads of an error

    private func end(of error: any Error) -> End {
        switch error {
        case let refused as Refused: .failed(refused.failure)
        case let error as OAuthLoginError: .failed(.signIn(error))
        case let error as TokenVaultError: end(of: error)
        case is CancellationError: .withNothingToSay
        default: neverThrown("performStore_unexpected_error_type")
        }
    }

    private func end(of error: TokenVaultError) -> End {
        switch error {
        case .providerMismatch: .failed(.storeFailed)
        case .accountRemoved: .withNothingToSay
        case .storageTemporarilyUnavailable: .failed(.storageUnavailable)
        case .temporarilyUnavailable, .credentialUnavailable, .credentialCorrupt, .reauthenticationRequired:
            neverThrown("performStore_refresh_only_error")
        }
    }

    /// An error that a store does not throw by the vault's contract. A development build stops at it, and a release logs it.
    private func neverThrown(_ code: StaticString) -> End {
        assertionFailure("performStore broke its contract: \(code)")
        log.emit(DiagEvent(provider: nil, operation: .performStore, outcome: .contractViolation, machineErrorCode: code))
        return .failed(.storeFailed)
    }
}
