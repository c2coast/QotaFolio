import Foundation
import Kit

/// What the panel's footer offers and says. `PanelFooterView` draws it. Whether "+" can be pressed is `AccountPresses.adding`'s
/// answer, and whether Refresh can is `AccountsStoring.canRefresh`'s.
nonisolated struct FooterWords: Hashable, Sendable {
    /// Whether there is an account, shown or hidden. With none the panel's body asks for the first one, so the footer has no "+",
    /// and there is no card to make compact.
    let hasAccount: Bool

    var offersAdd: Bool { hasAccount }
    var offersCompactCards: Bool { hasAccount }

    /// The tip of the `…`, which names what its menu holds.
    var menu: String { hasAccount ? "Refresh, Compact Cards, Settings, Quit" : "Refresh, Settings, Quit" }
    var menuAloud: String { "More: \(menu)" }

    /// The menu's first item, which names the work and not the press while a Refresh runs.
    static func refresh(isRunning: Bool) -> String { isRunning ? "Refreshing…" : "Refresh Now" }

    /// The tip of "+". A full list is the one reason that it gives. While a sign-in is open "+" is dimmed, and the tip offers it
    /// all the same.
    static func add(fullListReason: String?) -> String { fullListReason ?? "Add an account (⌘N)" }

    /// When the newest reading came, as the footer draws it and as VoiceOver says it.
    struct Updated: Hashable, Sendable {
        let drawn: String
        let aloud: String
    }

    /// The newest reading of every account in `readings`, or nil when there is none. The store has the hidden accounts there
    /// too, so the time can be that of an account that no card shows.
    static func updated(_ readings: AccountReadings, in words: TimeWords) -> Updated? {
        guard let newest = readings.values.compactMap(\.last?.at).max() else { return nil }
        let clock = words.day(newest)
        return Updated(drawn: "Updated \(clock)", aloud: "Readings updated at \(clock)")
    }
}
