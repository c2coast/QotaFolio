import Foundation
import Kit

/// What a person can do to an account: sign in again, rename, remove, move, hide and add. Each is written here once, for every
/// place that offers it: a card in the panel, its menu, VoiceOver's actions on a line, the footer's "+", the empty panel's
/// button, a row and the Add button in Settings, and the Health list. The "Add as a new account" of a failed sign-in step is
/// the sign-in form's own, and does not come here.
///
/// `reconnect`, `remove` and `rename` can be refused, and each does the work and gives back what came of it. `write`,
/// `setShown` and `add` give back nothing. No press asks first or speaks after, because the places differ in both: the panel
/// asks in its own window and keeps a refused question open, Settings asks in a dialog and puts the refusal in the row, and
/// Health says nothing. A refusal comes back as the sentence that a person reads and VoiceOver speaks. No answer can be
/// dropped without `_ =`.
///
/// `AccountItems` says which of these a menu offers, `AccountMove` works out a new order, and `AccountActionWords` has the
/// words.
@MainActor public struct AccountPresses {
    private let list: any AccountCataloging
    private let signIns: any AddFlowPresenting
    private let visibility: any AccountVisibilityControlling

    public init(list: any AccountCataloging, signIns: any AddFlowPresenting, visibility: any AccountVisibilityControlling) {
        (self.list, self.signIns, self.visibility) = (list, signIns, visibility)
    }

    /// What can be done to the account at this place, from 0, among the accounts that a menu's place shows.
    func items(at place: Int, of count: Int) -> AccountItems {
        AccountItems(place: place, count: count, listIsUnreadable: list.loadState == .unreadable, signInIsOpen: signIns.activeFlow != nil)
    }

    // MARK: - Sign in again and remove

    /// Starts the account's sign-in again. Gives back why it did not start, or nil.
    func reconnect(_ id: AccountID) -> String? {
        signIns.beginReauth(id).map(accountReconnectRefusalReason)
    }

    /// Removes the account, its sign-in and its history. Gives back why the press removed nothing, or nil.
    func remove(_ id: AccountID) -> String? {
        signIns.removeAccount(id).map(accountRemovalRefusalReason)
    }

    // MARK: - Rename

    /// What came of a rename.
    enum Renaming: Equatable {
        /// The name is empty, or is the account's name already. This is neither of the other two: the panel's question is
        /// done and closes, and Settings leaves an earlier refusal where it stands.
        case nothingToDo
        /// The list has the new name, without the spaces round it.
        case renamed(to: String)
        /// The name is unchanged. The value is the sentence that says why.
        case refused(String)

        /// Why the name is unchanged, for the panel, whose question stays open on a refusal and closes on the other two.
        var refusal: String? {
            if case .refused(let reason) = self { reason } else { nil }
        }
    }

    /// Gives the account a name, and then reads the list back, because the list can decline the write and says nothing.
    ///
    /// - Parameter asked: the name that a new one is held against. Settings passes the one that its dialog opened with. The
    ///   panel passes none, and then it is the name that the list has at the press.
    func rename(_ id: AccountID, from asked: String? = nil, to name: String) -> Renaming {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != asked ?? self.name(of: id) else { return .nothingToDo }
        list.rename(id, to: name)
        guard self.name(of: id) == name else {
            return .refused(AccountActionWords.notRenamed(listIsUnreadable: list.loadState == .unreadable))
        }
        return .renamed(to: name)
    }

    private func name(of id: AccountID) -> String? { list.accounts.first { $0.id == id }?.name }

    // MARK: - Move

    /// Works out a move among the accounts that the place shows, in the list's order: the visible ones in the panel, all of
    /// them in Settings. Nil when the account would stay where it is. Nothing is written until `write`.
    func move(_ id: AccountID, _ way: AccountWay, among shown: [AccountID]) -> AccountMove? {
        AccountMove(id, way, among: shown, of: list.accounts.map(\.id))
    }

    /// Writes the move. The panel and Settings both call it, the panel inside its spring.
    func write(_ move: AccountMove) {
        list.reorder(move.order)
    }

    // MARK: - Hide

    /// Why the account may not be hidden, or nil when it may. Settings reads it as it draws, so the switch of the last visible
    /// account is dimmed and has its reason before anybody presses it.
    func hidingRefusal(of id: AccountID) -> String? {
        let visible = Set(list.accounts.map(\.id).filter { visibility.isVisible($0) })
        return accountVisibilityRefusal(hiding: id, visibleAccountIDs: visible)
    }

    /// Shows the account or hides it. The store keeps the last visible account shown.
    func setShown(_ isShown: Bool, _ id: AccountID) {
        visibility.setVisible(isShown, for: id)
    }

    // MARK: - Add

    /// Whether an account can be added now, for a button that is dimmed when it cannot.
    struct Adding: Equatable {
        let mayBegin: Bool
        /// Why not, when the list is full. The button says no other reason. An account that is being added already counts
        /// toward the limit, so the list can be full because of it.
        let fullListReason: String?
    }

    var adding: Adding {
        let reason = accountLimitReason(list)
        return Adding(mayBegin: signIns.activeFlow == nil && reason == nil && list.loadState != .unreadable, fullListReason: reason)
    }

    /// Opens the form that adds an account. It opens on a full list too, because the Health list does not dim its "Add
    /// Account…", which also shows when accounts exist, and then Continue says why. It does nothing while a sign-in is open or
    /// the app quits.
    func add() {
        signIns.beginAddFlow()
    }
}
