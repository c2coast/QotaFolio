import Kit

/// More of Settings' identifiers. Some are in `AXIdentifiers`, and some are written where they are used.
nonisolated enum SettingsAXIdentifiers {
    static let addFlow = "qotafolio.settings.accounts.addFlow"
    static let accountsFull = "qotafolio.settings.accounts.full"
    static let launchAtLogin = "qotafolio.settings.launchAtLogin"
    static let appearance = "qotafolio.settings.appearance"
    static let stripShows = "qotafolio.settings.stripShows"
    static let deck = "qotafolio.settings.deck"
    static let deckPanes = "qotafolio.settings.deck.panes"
    static let alertsEnabled = "qotafolio.settings.alerts.enabled"
    static let alertsPermission = "qotafolio.settings.alerts.permission"
    static func accountActions(_ id: AccountID) -> String {
        "qotafolio.settings.account.\(AXIdentifiers.name(of: id)).actions"
    }
    static func accountRefusal(_ id: AccountID) -> String {
        "qotafolio.settings.account.\(AXIdentifiers.name(of: id)).refusal"
    }
}
