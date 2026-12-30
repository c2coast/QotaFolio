import Kit
import SwiftUI

/// How the panel's parts move, from the design's timings.
nonisolated enum PanelMotion {
    /// The card's animation, and nothing at all for someone who has asked for less movement.
    static func card(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : Tokens.Motion.card.animation
    }

    static let dissolve: Animation = Tokens.Motion.dissolve.animation

    /// A part that goes from the spot where another comes.
    static let leave: Animation = Tokens.Motion.leave.animation

    static let hover: Animation = Tokens.Motion.hover.animation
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
