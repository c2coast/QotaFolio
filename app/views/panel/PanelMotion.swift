import Kit
import SwiftUI

/// How the panel's parts move, and what someone who has asked for less movement gets in its place. The timings of the first four
/// are the design's. A nil from the curve of the card or of a part of the carry is no motion: the change is there at once.
nonisolated enum PanelMotion {
    /// The card's animation, and nothing at all for someone who has asked for less movement.
    static func card(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : Tokens.Motion.card.animation
    }

    static let dissolve: Animation = Tokens.Motion.dissolve.animation

    /// A part that goes from the spot where another comes.
    static let leave: Animation = Tokens.Motion.leave.animation

    static let hover: Animation = Tokens.Motion.hover.animation

    /// The curve that the fade of a card's part has of its own, or nil where the fade goes on the card's motion. It has one only
    /// where the card has no motion: the panel then takes its new height in one frame, and this fade is the whole of the change
    /// that a person is shown.
    static func ownFade(reduceMotion: Bool) -> Animation? { reduceMotion ? dissolve : nil }

    /// The fill of a limit's bar goes to a new reading. For someone who has asked for less movement it goes there sooner, on the
    /// curve of a dissolve, and not at once.
    static func fill(reduceMotion: Bool) -> Animation { reduceMotion ? dissolve : .smooth(duration: 0.6) }

    // MARK: - The carry

    // The carried card rides the pointer, and no motion comes between them.

    /// The resting cards step aside, each time the carried card would land elsewhere.
    static func part(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.3) }

    /// The carried card is lifted, and comes to rest again.
    static func lift(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.25) }

    /// The carried card is let go. The new order is written inside this one, on the motion of `move`.
    static func drop(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.35) }

    /// The cards take a new order.
    static func move(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.3) }

    /// How large the carried card is drawn. Its shadows come all the same for someone who has asked for less movement, so it is
    /// still told from the others.
    static func liftedScale(isLifted: Bool, reduceMotion: Bool) -> Double { isLifted && !reduceMotion ? 1.02 : 1 }

    // MARK: - A press on one of the panel's round buttons

    static let press: Animation = .easeOut(duration: 0.1)

    /// How large the button is drawn.
    static func pressedScale(isPressed: Bool, reduceMotion: Bool) -> Double { isPressed && !reduceMotion ? 0.96 : 1 }
}

extension Timing {
    nonisolated var animation: Animation {
        switch curve {
        case .smooth: .smooth(duration: duration)
        case .easeOut: .easeOut(duration: duration)
        case .easeInOut: .easeInOut(duration: duration)
        }
    }
}
