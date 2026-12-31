import Kit
import Observation

/// Which accounts the panel, the batteries and `qota` show, for whoever asks and for the switch in Settings that hides one.
/// The app keeps the hidden ones in its preferences, and a tool holds them still. The view makes its own binding of the two.
@MainActor public protocol AccountVisibilityControlling: AnyObject, Observable {
    func isVisible(_ accountID: AccountID) -> Bool
    func setVisible(_ visible: Bool, for accountID: AccountID)
}

/// Why an account may not be hidden, in the words of the dimmed switch's tip and of its hint for VoiceOver, or nil when it
/// may and when it is hidden already. One account always stays visible, because the panel and the menu bar's batteries would have nothing to show, and this
/// is the one place that says so.
///
/// Settings asks before it draws, so the switch on the last visible account arrives dimmed and
/// carrying its reason and the user never meets a bounce-back. The visibility controller asks
/// again before it writes, so a caller that drew no switch is refused the same way.
nonisolated func accountVisibilityRefusal(hiding accountID: AccountID, visibleAccountIDs: Set<AccountID>) -> String? {
    guard visibleAccountIDs == [accountID] else { return nil }
    return "This is the only visible account. Show another account first, then hide this one."
}
