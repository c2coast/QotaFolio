import Kit

/// The words of what a person can do to an account, for the panel, its cards' menu, VoiceOver's actions on a line, and
/// Settings. A sentence that two places say is written here once. Where the panel and Settings say different words for one
/// thing, both are here under the name of their place, and each stays what it is. The names in a menu are `AccountItem`'s,
/// and a full list's sentence is `accountLimitReason`'s. The Health list's buttons have their names in Kit.
nonisolated enum AccountActionWords {
    /// The button that begins an add, in the panel's footer and in Settings.
    static let add = "Add Account…"

    /// The question before a removal.
    static func removalQuestion(_ account: Account) -> String { "Remove \(account.name)?" }

    /// What a removal does, under its question.
    static let removalPromise = "Its saved sign-in and its usage history will be deleted from this Mac. Adding the account again does not bring the history back. Where the provider allows it, QotaFolio also ends the permission it created for itself. Your account is not touched and no other app is signed out."

    /// What VoiceOver says once an account has its new name. Settings says it, and the panel does not.
    static func renamed(to name: String) -> String { "Renamed to \(name)" }

    /// What VoiceOver says once an account has moved, among the accounts of the place that was pressed.
    static func moved(_ name: String, _ move: AccountMove) -> String {
        "Moved \(name) to position \(move.position.formatted()) of \(move.count.formatted())"
    }

    /// The name of an account's `…` for VoiceOver. The account's name is in it, because up to twenty of these buttons are in
    /// one list, and one that said "More actions" alone would not say whose menu removes an account.
    static func moreActions(for name: String) -> String { "More actions for \(name)" }

    /// The panel's own words.
    enum Panel {
        /// The heading of the question that renames an account.
        static let rename = "Rename account"
        /// The button that removes the account, under its question.
        static let remove = "Remove"
        /// The tip of an account's `…`.
        static let moreActions = "More actions"
    }

    /// Settings' own words.
    enum Settings {
        /// The title of the alert that renames an account.
        static let rename = "Rename Account"
        /// The button that removes the account, under its question.
        static let remove = "Remove Account"
        /// The tip of an account's `…`.
        static let moreActions = "Rename, reconnect, move to top, remove"
    }
}

/// Why a rename did not reach the device.
///
/// The list answers nothing to a rename, so whoever renames reads the name back. A list that turned unreadable while the
/// question was open leaves the name as it was, and without the look back the app would say that the rename happened.
public nonisolated enum AccountRenameRefusal: Equatable, Sendable {
    /// The app is quitting, and it holds account changes closed until the process exits.
    case accountChangesAreClosed
    /// The account list could not be read, so it could not be written either.
    case accountListUnreadable
    /// The list was asked and the account still carries its old name.
    case renameWasNotApplied
}

/// Why the name on the device is unchanged, in the words a user reads and VoiceOver speaks.
public nonisolated func accountRenameRefusalReason(_ refusal: AccountRenameRefusal) -> String {
    switch refusal {
    case .accountChangesAreClosed:
        "QotaFolio is finishing quitting. The name was not changed."
    case .accountListUnreadable:
        "QotaFolio cannot read your account list right now. The name was not changed."
    case .renameWasNotApplied:
        "QotaFolio could not change this name. The account still uses its old name."
    }
}

/// Why the account is still in the list, in the words a user reads and VoiceOver speaks.
///
/// One sentence per guard `AccountLifecycleCoordinator.removeAccount` returns on. Adding a guard
/// there adds a case here, and adding a case here is what makes the compiler ask for a sentence.
public nonisolated func accountRemovalRefusalReason(_ refusal: AccountRemovalRefusal) -> String {
    switch refusal {
    case .accountChangesAreClosed:
        "This account was not removed. QotaFolio is finishing quitting, and nothing is being deleted."
    case .accountListUnreadable:
        "QotaFolio cannot read your account list right now. This account was not removed."
    case .accountAlreadyRemoved:
        "This account is no longer in your list."
    case .removalWasNotApplied:
        "QotaFolio could not remove this account. It is still in your list."
    }
}

/// Why the account is still signed out, in the words a user reads and VoiceOver speaks.
///
/// One sentence per case of `AccountReconnectRefusal`, and every one of them leads with the press.
/// The user pressed a button and nothing happened; "Reconnecting did not start" is the fact they
/// are missing, and it is the one clause here that can never stop being true. The cause follows,
/// in the tense it is true in: an admission stays closed for as long as the operation that closed
/// it runs, while a sign-in that was in progress can be over by the time this is read.
public nonisolated func accountReconnectRefusalReason(_ refusal: AccountReconnectRefusal) -> String {
    switch refusal {
    case .accountChangesAreClosed:
        "Reconnecting did not start. QotaFolio is finishing quitting, and nothing is being deleted."
    case .anotherAccountFlowIsOpen:
        "Reconnecting did not start. QotaFolio was already signing in to an account."
    case .accountListUnreadable:
        "Reconnecting did not start. QotaFolio cannot read your account list right now."
    case .accountIsNoLongerListed:
        "Reconnecting did not start. This account is no longer in your list."
    }
}
