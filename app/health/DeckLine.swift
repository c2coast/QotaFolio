import Foundation
import Kit

/// The line for the Deck's switch, "Show the Deck over iTerm2", which is `DeckSwitch.isOn`.
public nonisolated enum DeckLine {
    public static func line(isOn: Bool) -> HealthLine {
        guard isOn else {
            return HealthLine(
                part: .deck, title: "The Deck", says: "The Deck is off.", state: .needsYou,
                step: .init(words: "Turn on Show the Deck over iTerm2 in QotaFolio's Settings.", action: .turnDeckOn)
            )
        }
        return HealthLine(part: .deck, title: "The Deck", says: "The Deck shows over iTerm2.", state: .ok)
    }
}
