import Foundation
import Kit

/// The removal of an account: its row, its place in the polling, its sign-in in the Keychain, its usage history, and what
/// else on this Mac names it.
///
/// The account is off the list at once. The write of the list drops its row and notes the removal, in one transaction. The
/// sign-in goes in a task that nobody watches and the quit waits for, and so do the history and the rest, which
/// `RemovedAccounts` lists. A sign-in that the Keychain will not delete is tried once more at the quit, and the next
/// launch's sweep deletes what is left even then. What `RemovedAccounts` could not finish is tried again at the same two
/// moments.
@MainActor
final class AccountRemovals {
    private let catalog: any AccountCataloging
    private let store: any AccountsStoring
    private let vault: QotaFolioTokenVault
    private let removed: RemovedAccounts

    private var underWay: [UUID: Task<Void, Never>] = [:]
    /// The sign-ins that the Keychain would not delete, and whether each one's grant ends at the provider with it.
    private var refused: [AccountID: Bool] = [:]

    init(catalog: any AccountCataloging, store: any AccountsStoring, vault: QotaFolioTokenVault, removed: RemovedAccounts) {
        self.catalog = catalog
        self.store = store
        self.vault = vault
        self.removed = removed
    }

    /// Takes the account out of the list and the polling, and deletes its sign-in. The grant ends at the provider too, unless
    /// it may be a grant of an account that stays: `ProviderIdentityEnrollment.mayBeListed`. False when the list still holds
    /// the account, and then its sign-in stays.
    func remove(_ account: Account) -> Bool {
        catalog.remove(account.id)
        store.reconcile(accounts: catalog.accounts, reauthenticated: [:])
        guard !catalog.accounts.contains(where: { $0.id == account.id }) else { return false }
        deleteSignIn(of: account.id, endsGrant: !ProviderIdentityEnrollment.mayBeListed(removed: account, in: catalog.accounts))
        finishRemovals()
        return true
    }

    /// Deletes the history of a removed account and what else names it, once the list is written, because the note of the removal comes with
    /// that write. The launch calls it too, for a removal that an earlier run of the app did not finish.
    func finishRemovals() {
        run { [catalog, removed] in
            await catalog.drainPendingCommits()
            await removed.finish()
        }
    }

    /// Deletes the sign-in of an account that is not in the list. With `endsGrant` the vault ends the grant at the provider
    /// too, after the delete, so a network that does not answer keeps no sign-in on this Mac.
    func deleteSignIn(of id: AccountID, endsGrant: Bool) {
        run { await self.delete(id, endsGrant: endsGrant) }
    }

    private func run(_ work: @escaping @MainActor () async -> Void) {
        let id = UUID()
        underWay[id] = Task {
            await work()
            underWay[id] = nil
        }
    }

    /// Waits for everything under way, and tries once more each sign-in that the Keychain refused to delete and each removal
    /// that is not finished. For the quit, which owns the deadline.
    func finish() async {
        for work in underWay.values { await work.value }
        for (id, endsGrant) in refused { await delete(id, endsGrant: endsGrant) }
        await removed.finish()
    }

    private func delete(_ id: AccountID, endsGrant: Bool) async {
        do {
            try await vault.deleteTokens(for: id, endsGrant: endsGrant)
            refused[id] = nil
        } catch {
            refused[id] = endsGrant
        }
    }
}
