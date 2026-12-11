// The switch "Show the Deck over iTerm2": the one place the app reads whether the Deck may be on screen, and
// the one place it hears that answer change. Settings writes `wanted`. Whoever shows the Decks reads `isOn`
// and listens to `changes()`, closes every Deck when it goes off and shows them again when it goes on.
//
// The person's choice lives in the app's defaults beside the other settings, and it is on until he turns it
// off. A lane's app runs a hub, so it would show a Deck on his screen: the lane's launch hands `allowedHere`
// false unless it asks, and then `isOn` is no whatever the choice says. This file knows no knob and no stage.
import Foundation
import Observation

@MainActor @Observable
public final class DeckSwitch {
    public static let key = "settings.deck.showOverITerm2.v1"

    private var choice: Bool
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let allowedHere: Bool
    @ObservationIgnored private var listeners: [UUID: AsyncStream<Bool>.Continuation] = [:]

    public init(defaults: UserDefaults, allowedHere: Bool = true) {
        self.defaults = defaults
        self.allowedHere = allowedHere
        choice = defaults.object(forKey: Self.key) as? Bool ?? true
    }

    /// What the person chose. The switch in Settings shows and sets this.
    public var wanted: Bool {
        get { choice }
        set {
            guard newValue != choice else { return }
            let before = isOn
            choice = newValue
            defaults.set(newValue, forKey: Self.key)
            if isOn != before { for listener in listeners.values { listener.yield(isOn) } }
        }
    }

    /// Whether a Deck may be on screen now: what he chose, and a lane's leave.
    public var isOn: Bool { choice && allowedHere }

    /// The answer now, and then each change of it. The stream ends when its reader stops listening.
    public func changes() -> AsyncStream<Bool> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.listeners[id] = nil }
        }
        continuation.yield(isOn)
        return stream
    }
}
