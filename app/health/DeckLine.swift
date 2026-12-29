import Foundation
import Kit

/// The line for the Deck's switch, "Show the Deck over iTerm2", which is `DeckSwitch.isOn`: the default for every
/// session. A session whose own Deck a person turned off or on changes nothing here.
public nonisolated enum DeckLine {
    public static func line(isOn: Bool) -> HealthLine {
        guard isOn else {
            return HealthLine(
                part: .deck, title: "The Deck", says: "The Deck is off by default.", state: .off,
                step: .init(.turnDeckOn)
            )
        }
        return HealthLine(part: .deck, title: "The Deck", says: "The Deck shows over iTerm2 by default.", state: .ok)
    }
}
