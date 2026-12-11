import CoreGraphics
import Foundation

// The Deck's window, as rules. What is pure here is all of this folder: the place a person gives the Deck, how a
// drag and a resize change it, the memory of it, the level, the follower that decides when to look at iTerm2's
// window, which Deck shows for which session, and which push goes out next. These are values and functions that
// take the world as parameters. This folder imports Foundation, CoreGraphics for its geometry, ITerm2, and Kit for its
// decks and focus, and nothing else. It reads no clock, finds no window and opens no panel.
//
// The panel itself is the app's, in `panel/` below this folder, with a wall of its own. It feeds these rules what it
// reads, in these values: a window's frame from the window list, the screen's
// visible frame, the mouse, the time as a `Duration` since a start the caller counts from, and the system's notices.
// It draws what they say and sets nothing they do not say.
//
// Every frame in this folder has its origin at the bottom left and y growing up, as AppKit's, in points.
// `WindowRecord.cocoaFrame` turns the window list's bounds into one.

/// What a frame is kept against: a rectangle, which is iTerm2's window or the pane's text area, the screen's
/// visible frame, and the smallest sizes the Deck may have. The smallest sizes come from the Deck's page, for the
/// present count of cards, and are the app's to give.
public nonisolated struct Surroundings: Equatable, Sendable {
    /// The rectangle a place is kept against: the window, or the pane.
    public let window: CGRect
    public let screen: CGRect
    public let smallest: Smallest

    public init(window: CGRect, screen: CGRect, smallest: Smallest) {
        self.window = window
        self.screen = screen
        self.smallest = smallest
    }
}
