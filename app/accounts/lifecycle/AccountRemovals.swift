import Foundation
import Kit

/// The removal of an account: its row, its place in the polling, and its sign-in in the Keychain.
///
/// The row goes at once, and the sign-in goes in a task that nobody watches and the quit waits for. A sign-in that the
/// Keychain will not delete is tried once more at the quit, and the next launch's sweep deletes what is left even then.
@MainActor
final class AccountRemovals {
    private let catalog: any AccountCataloging
    private let store: any AccountsStoring
    private let vault: QotaFolioTokenVault

    private var underWay: [UUID: Task<Void, Never>] = [:]
    /// The sign-ins that the Keychain would not delete, and whether each one's grant ends at the provider with it.
    private var refused: [AccountID: Bool] = [:]

    init(catalog: any AccountCataloging, store: any AccountsStoring, vault: QotaFolioTokenVault) {
        self.catalog = catalog
        self.store = store
        self.vault = vault
    }

    /// Takes the account out of the list and the polling, and deletes its sign-in. False when the list still holds it, and
    /// then its sign-in stays.
    func remove(_ id: AccountID) -> Bool {
        catalog.remove(id)
        store.reconcile(accounts: catalog.accounts, reauthenticated: [:])
        guard !catalog.accounts.contains(where: { $0.id == id }) else { return false }
        deleteSignIn(of: id, endsGrant: true)
        return true
    }

    /// Deletes the sign-in of an account that is not in the list. With `endsGrant` the vault ends the grant at the provider
    /// too, after the delete, so a network that does not answer keeps no sign-in on this Mac.
    func deleteSignIn(of id: AccountID, endsGrant: Bool) {
        let deletion = UUID()
        underWay[deletion] = Task {
            await delete(id, endsGrant: endsGrant)
            underWay[deletion] = nil
        }
    }

    /// Waits for every deletion under way, and tries each that the Keychain refused once more. For the quit, which owns the
    /// deadline.
    func finish() async {
        for deletion in underWay.values { await deletion.value }
        for (id, endsGrant) in refused { await delete(id, endsGrant: endsGrant) }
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
