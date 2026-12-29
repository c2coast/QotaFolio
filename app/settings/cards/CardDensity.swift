// How tall the panel's cards are while they are closed: regular, a card with a row for each limit, or compact, a card of
// one line, so that twenty accounts fit the panel without scrolling. An opened card is the same in both. The person
// chooses with "Compact Cards", in the panel's footer, and nothing changes the choice for him.
//
// The choice lives in the app's defaults beside the other settings, and it is regular until he changes it. The panel
// reads it from the environment, where `PanelRoot` puts it.
import Foundation
import Observation

public nonisolated enum CardDensity: String, CaseIterable, Sendable {
    case regular, compact
}

@MainActor @Observable
public final class CardDensityChoice {
    public static let key = "settings.panel.cardDensity.v1"

    private var chosen: CardDensity
    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        // A word this version does not know, as a later one may write, is read as regular and left as it is.
        chosen = defaults.string(forKey: Self.key).flatMap(CardDensity.init) ?? .regular
    }

    /// What the person chose. The footer's menu shows and sets this.
    public var density: CardDensity {
        get { chosen }
        set {
            guard newValue != chosen else { return }
            chosen = newValue
            defaults.set(newValue.rawValue, forKey: Self.key)
        }
    }
}
