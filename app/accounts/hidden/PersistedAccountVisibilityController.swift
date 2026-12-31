import Foundation
import Kit
import Observation

/// Which accounts the person hid, for as long as the app runs, and in the preferences between two launches.
///
/// It is `AccountVisibilityControlling` for the running app. `HiddenAccounts` is the list as it is stored, which `qota` reads
/// too. This is a folder apart from that one because `qota` compiles it whole, and has no list of accounts to hold the
/// hidden ones against.
///
/// Two rules hold here whoever asks. An account that is gone from the list is forgotten. And one account always stays visible
/// (`accountVisibilityRefusal`).
@MainActor @Observable
public final class PersistedAccountVisibilityController: AccountVisibilityControlling {
    private var hidden: Set<AccountID>

    @ObservationIgnored private let catalog: any AccountCataloging
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var observationIsCancelled = false

    public init(catalog: any AccountCataloging, defaults: UserDefaults) {
        self.catalog = catalog
        self.defaults = defaults
        hidden = HiddenAccounts.ids(in: defaults)
        reconcileWithCatalog()
        // Written whether or not it changed, so that a stored string that is no id does not stay.
        HiddenAccounts.store(hidden, in: defaults)
        armCatalogObservation()
    }

    public func isVisible(_ accountID: AccountID) -> Bool {
        !hidden.contains(accountID)
    }

    /// Shows the account or hides it. The last visible account stays, and an account that is not in the list is nothing to
    /// hide. `AccountPresses.setShown` asks the rule first and gives back its sentence. The rule is held again here, where the
    /// write happens.
    public func setVisible(_ visible: Bool, for accountID: AccountID) {
        reconcileWithCatalog()

        let listed = Set(catalog.accounts.map(\.id))
        guard listed.contains(accountID) else { return }
        if visible {
            commit(hidden.subtracting([accountID]))
        } else if accountVisibilityRefusal(hiding: accountID, visibleAccountIDs: listed.subtracting(hidden)) == nil {
            commit(hidden.union([accountID]))
        }
    }

    /// Follows the list no longer. The runtime calls it as the app quits.
    public func cancelObservation() {
        observationIsCancelled = true
    }

    private func armCatalogObservation() {
        guard !observationIsCancelled else { return }

        withObservationTracking {
            _ = catalog.loadState
            _ = catalog.accounts.map(\.id)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, !self.observationIsCancelled else { return }
                self.reconcileWithCatalog()
                self.armCatalogObservation()
            }
        }
    }

    /// Repairs the stored preference against the catalog the app actually has.
    ///
    /// The force-unhide below is the same invariant `setVisible` refuses on, enforced from
    /// the other side, and it is correct. Removing an account can empty the visible set without
    /// anybody hiding anything: hide A while B is visible, then remove B. Left alone, the panel
    /// and the status strip would have nothing to show and the only way back would be a Settings
    /// switch the user cannot find a reason to look for. The first account in display order is
    /// the one restored, because that is the row at the top of the user's own list.
    ///
    /// It stays silent, and that is also correct: nothing the user just did was refused. The
    /// Settings footer states the rule, so the account that comes back is not unexplained.
    private func reconcileWithCatalog() {
        guard catalog.loadState == .loaded else { return }

        let listed = catalog.accounts.map(\.id)
        var next = hidden.intersection(listed)
        if let first = listed.first, next.count == listed.count { next.remove(first) }
        commit(next)
    }

    private func commit(_ next: Set<AccountID>) {
        guard next != hidden else { return }
        hidden = next
        HiddenAccounts.store(hidden, in: defaults)
    }
}
