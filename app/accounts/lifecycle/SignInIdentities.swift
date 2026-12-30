import Kit

/// Whose account a sign-in is, as its provider says, and what follows from it for the list: whether a new sign-in is kept,
/// whether the grant of one that is not kept is ended, and what an account's row and history become.
@MainActor
final class SignInIdentities {
    private let catalog: any AccountCataloging
    private let store: any AccountsStoring
    private let vault: QotaFolioTokenVault
    private let makeSource: @Sendable (Provider) -> any ProviderIdentityFetching
    /// How long the provider has to answer.
    private let patience: Duration

    /// The questions about accounts of the list, asked in the background, one account after the other.
    private var asking: Task<Void, Never>?
    /// The sign-in that each account got last since the launch. An answer about an account of the list counts only for the
    /// sign-in it was asked with, and this says whether another has come since.
    private var newest: [AccountID: CredentialRevision] = [:]

    init(catalog: any AccountCataloging, store: any AccountsStoring, vault: QotaFolioTokenVault,
         makeSource: @escaping @Sendable (Provider) -> any ProviderIdentityFetching, patience: Duration) {
        self.catalog = catalog
        self.store = store
        self.vault = vault
        self.makeSource = makeSource
        self.patience = patience
    }

    // MARK: - A new sign-in

    /// Asks the provider whose account a sign-in is, or gives nil when it did not say in time.
    ///
    /// No failure here stops a sign-in. Refusing an add because a request timed out would keep a legitimate account out, and
    /// an account with no identity is one that the app supports. So it throws `CancellationError` and nothing else, as soon
    /// as the task that asks is cancelled: a cancelled sign-in then lets go of the vault's place for its account at once,
    /// and not when the provider answers.
    func whose(_ provider: Provider,
               token: @escaping @Sendable () async throws -> ValidAccessToken) async throws -> Account.ProviderIdentity? {
        let (source, patience) = (makeSource(provider), patience)
        let question = Task { try? await source.fetchIdentity(token: token()) }
        defer { question.cancel() }
        return try await joinFlight(Task {
            await awaitWithinTerminationDeadline(patience) { await question.value } ?? nil
        })
    }

    /// Why a sign-in of this account is not kept, or nil when it is. An identity that nobody knows refuses nothing.
    func refusal(of identity: Account.ProviderIdentity?, for request: CredentialStoreRequest) -> AccountFlowFailure? {
        guard let identity else { return nil }
        let listed = ProviderIdentityEnrollment.existingAccount(
            matching: identity, provider: request.provider, in: catalog.accounts, excluding: request.accountID)
        switch request.purpose {
        case .add:
            return listed.map { .alreadyConnected(accountName: $0.name) }
        case .reauthenticate:
            // An account that is gone from the list was removed, and its reconnect was cancelled with it.
            guard let row = catalog.accounts.first(where: { $0.id == request.accountID }) else { return nil }
            if let listed { return .anotherAccount(accountName: row.name, other: .listed(name: listed.name)) }
            // By the reconnect rule this sign-in would forget the account's history. A person who signs in again to an
            // account did not ask for that, so the account stays as it is.
            guard Reconnect(kept: row.identity, signedIn: identity) == .forget else { return nil }
            return .anotherAccount(accountName: row.name, other: catalog.isFull ? .newInAFullList : .new)
        }
    }

    /// Whether a grant that is not kept is ended at the provider: only when the provider said whose it is, and it cannot be
    /// a grant of an account in the list. Any other is dropped.
    func mayEnd(_ identity: Account.ProviderIdentity?, of provider: Provider) -> Bool {
        !ProviderIdentityEnrollment.mayBeListed(identity, provider: provider, in: catalog.accounts)
    }

    /// Settles an account that has just got this sign-in, by the reconnect rule.
    func settle(_ signIn: CredentialStoreReceipt, as identity: Account.ProviderIdentity?) {
        newest[signIn.accountID] = signIn.revision
        Reconnect.settle(signIn.accountID, signedIn: identity, catalog: catalog, store: store)
    }

    // MARK: - The accounts of the list

    /// Asks about every account whose identity is unknown or in doubt. An account with no identity takes no part in the
    /// check for a second sign-in to one account, so a flow that starts asks first: a grant comes back from a browser or a
    /// device code many seconds later, and the answers are in place by then.
    func askAboutUnknowns() {
        ask(about: ProviderIdentityEnrollment.awaitingIdentity(in: catalog.accounts))
    }

    /// Asks about every account whose identity is in doubt.
    func askAboutDoubts() {
        ask(about: catalog.accounts.filter(\.identityInDoubt))
    }

    func stopAsking() {
        asking?.cancel()
    }

    private func ask(about accounts: [Account]) {
        guard asking == nil, !accounts.isEmpty else { return }
        asking = Task {
            try? await settleEach(of: accounts)
            asking = nil
        }
    }

    /// Asks about one account after the other, and settles each by its answer, until `stopAsking`.
    private func settleEach(of accounts: [Account]) async throws {
        for account in accounts {
            let asked = newest[account.id]
            let identity = try await whose(account.provider) { [vault] in try await vault.getValidToken(accountID: account.id) }
            // A sign-in that came meanwhile has settled the account, and this answer is about the one before.
            guard newest[account.id] == asked else { continue }
            Reconnect.settle(account.id, signedIn: identity, catalog: catalog, store: store)
        }
    }
}
