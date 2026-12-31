import Kit
import Observation

/// Which accounts the panel, the batteries and `qota` show, for whoever asks and for the switch in Settings that hides one.
/// The app keeps the hidden ones in its preferences, and a tool holds them still. The view makes its own binding of the two.
@MainActor public protocol AccountVisibilityControlling: AnyObject, Observable {
    func isVisible(_ accountID: AccountID) -> Bool
    func setVisible(_ visible: Bool, for accountID: AccountID)
}

/// Why a visibility change was refused.
///
/// One case, because there is one rule. The type exists so that a refusal is a value the caller
/// has to read: answered with a bare `return`, the switch bound to the rule reads the unchanged
/// value back and animates itself on again, so the user sees a rejection they cannot read.
public nonisolated enum AccountVisibilityRefusal: Equatable, Sendable {
    /// Hiding this account would leave the panel and the status strip with nothing to show.
    case lastVisibleAccount
}

/// The sentence a user reads when a visibility change is refused.
///
/// One sentence, one call site. It is the tooltip on the dimmed switch and the hint VoiceOver
/// speaks, so a user who reaches the control by pointer or by keyboard is told the same thing.
public nonisolated func accountVisibilityRefusalReason(
    _ refusal: AccountVisibilityRefusal
) -> String {
    switch refusal {
    case .lastVisibleAccount:
        "This is the only visible account. Show another account first, then hide this one."
    }
}

/// The one place the rule "one account always stays visible" is decided.
///
/// Settings asks before it draws, so the switch on the last visible account arrives dimmed and
/// carrying its reason and the user never meets a bounce-back. The visibility controller asks
/// again before it writes, so a caller that drew no switch is refused the same way and told why.
public nonisolated func accountVisibilityRefusal(
    hiding accountID: AccountID,
    visibleAccountIDs: Set<AccountID>
) -> AccountVisibilityRefusal? {
    // An account that is already hidden has nothing to refuse: hiding it changes nothing.
    guard visibleAccountIDs.contains(accountID) else { return nil }
    return visibleAccountIDs.count > 1 ? nil : .lastVisibleAccount
}
