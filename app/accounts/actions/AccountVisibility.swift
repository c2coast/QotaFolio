import Kit
import Observation

/// Says whether an account is shown, and shows or hides it. The app's one keeps the hidden accounts in its preferences. A
/// tool has one of its own, which keeps nothing.
@MainActor public protocol AccountVisibilityControlling: AnyObject, Observable {
    func isVisible(_ accountID: AccountID) -> Bool
    func setVisible(_ visible: Bool, for accountID: AccountID)
}

/// Why an account may not be hidden, in the words of the dimmed switch's tip and of its hint for VoiceOver. Nil when it may,
/// and when it is hidden already. One account always stays visible, or the panel and the batteries would have nothing to show.
///
/// Settings reads it before anyone presses, so the last visible account's switch is dimmed and says why.
/// `PersistedAccountVisibilityController` holds the same rule where it writes, whoever asks.
nonisolated func accountVisibilityRefusal(hiding accountID: AccountID, visibleAccountIDs: Set<AccountID>) -> String? {
    guard visibleAccountIDs == [accountID] else { return nil }
    return "This is the only visible account. Show another account first, then hide this one."
}
