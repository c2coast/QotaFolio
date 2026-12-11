import CoreGraphics
import Foundation

/// A place the owner gave the Deck: its offset from the bottom centre of a rectangle, and its size. The rectangle is
/// its iTerm2 window, or its pane, and the place does not say which: the memory keeps one place for each kind.
///
/// `dx` is the Deck's centre minus the rectangle's centre, and `dy` is the Deck's bottom minus the rectangle's bottom,
/// so the Deck keeps its place when the rectangle moves, and keeps its distance from its bottom centre when the
/// rectangle is resized. A Deck has no place until the owner gives it one: it is at home.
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

    /// The place of `frame` against `window`, which is iTerm2's window or a pane's text area.
    public init?(frame: CGRect, in window: CGRect) {
        self.init(dx: frame.midX - window.midX, dy: frame.minY - window.minY, width: frame.width, height: frame.height)
    }

    /// The Deck's frame in `surroundings`, against `surroundings.window`: the window, or the pane when the place is
    /// kept against the pane.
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

/// The default place, which is no place at all: the Deck at the bottom right of its window. Against a pane whose
/// agent rows are known, home is over the rows' times and tokens: see `frame(of:rows:primaryHeight:in:)`.
///
/// The Deck covers the right side of the agent rows under the prompt, each agent's time and tokens, and leaves their
/// names on the left visible. In the owner's session that was 1251 of the window's 1864 points wide and 180 points
/// tall with two agents. The app knows the window and not the rows, so home is that share of the window's width, at
/// its right, a margin in from its right and its bottom.
public nonisolated enum Home {
    /// How far home sits in from the window's right edge and up from its bottom.
    public static let margin: Double = 16
    /// The share of the window's width home takes: 1251 of 1864 points.
    public static let share: Double = 0.67
    /// The height with two agents in the owner's session. More cards grow it through the smallest sizes.
    public static let height: Double = 180
    /// A drop this close to home, in the centre, the bottom, the width and the height, settles at home.
    public static let snap: Double = 14

    /// The home place of a window: its right edge a margin in from the window's, its bottom a margin up.
    public static func place(in window: CGRect) -> Place {
        let width = max(window.width * share, 1)
        return Place(dx: window.width / 2 - margin - width / 2, dy: margin, width: width, height: height)!
    }

    /// Whether a frame dropped here lies within the snap of the home frame, so that it settles there and the
    /// memory forgets its place.
    public static func snaps(_ frame: CGRect, in surroundings: Surroundings) -> Bool {
        snaps(frame, home: place(in: surroundings.window).frame(in: surroundings))
    }
}
