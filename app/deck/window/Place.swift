import CoreGraphics
import Foundation

/// A place the owner gave the Deck: its offset from its iTerm2 window's bottom centre, and its size.
///
/// `dx` is the Deck's centre minus the window's centre, and `dy` is the Deck's bottom minus the window's bottom,
/// so the Deck keeps its place when the window moves, and keeps its distance from the window's bottom centre when
/// the window is resized. A Deck has no place until the owner gives it one: it is at home.
public nonisolated struct Place: Equatable, Sendable {
    public let dx: Double
    public let dy: Double
    public let width: Double
    public let height: Double

    /// A place has a size, and nothing in it is infinite or not a number.
    public init?(dx: Double, dy: Double, width: Double, height: Double) {
        guard [dx, dy, width, height].allSatisfy(\.isFinite), width > 0, height > 0 else { return nil }
        self.dx = dx
        self.dy = dy
        self.width = width
        self.height = height
    }

    public var size: CGSize { CGSize(width: width, height: height) }

    /// The place of `frame` against `window`.
    public init?(frame: CGRect, in window: CGRect) {
        self.init(dx: frame.midX - window.midX, dy: frame.minY - window.minY, width: frame.width, height: frame.height)
    }

    /// The Deck's frame in `surroundings`.
    ///
    /// The size is the smallest allowed size that holds the place's: when the cards outgrow the owner's size, the
    /// Deck grows about its bottom centre, and the place keeps the owner's size. The frame is then kept on the
    /// screen: no wider or taller than it, and not past an edge of it.
    public func frame(in surroundings: Surroundings) -> CGRect {
        let window = surroundings.window, screen = surroundings.screen
        let held = surroundings.smallest.fitting(size)
        let width = min(held.width, screen.width), height = min(held.height, screen.height)
        let x = window.midX + dx - width / 2
        let y = window.minY + dy
        return CGRect(
            x: min(max(x, screen.minX), screen.maxX - width),
            y: min(max(y, screen.minY), screen.maxY - height),
            width: width,
            height: height)
    }
}

/// The default place, which is no place at all: the Deck along the bottom of its window.
///
/// These numbers are the first cut of a look, and the owner's eye settles them: the Deck as wide as the window
/// less a margin on each side, a margin up from the window's bottom, and a height that holds one strip of cards.
public nonisolated enum Home {
    public static let margin: Double = 16
    public static let height: Double = 120
    /// A drop this close to home, in the centre, the bottom, the width and the height, settles at home.
    public static let snap: Double = 14

    /// The home place of a window. A window narrower than a margin on each side has a Deck of its own width.
    public static func place(in window: CGRect) -> Place {
        let width = max(window.width - 2 * margin, 1)
        return Place(dx: 0, dy: margin, width: width, height: height)!
    }

    /// Whether a frame dropped here lies within the snap of the home frame, so that it settles there and the
    /// memory forgets its place.
    public static func snaps(_ frame: CGRect, in surroundings: Surroundings) -> Bool {
        let home = place(in: surroundings.window).frame(in: surroundings)
        return abs(frame.midX - home.midX) < snap && abs(frame.minY - home.minY) < snap
            && abs(frame.width - home.width) < snap && abs(frame.height - home.height) < snap
    }
}
