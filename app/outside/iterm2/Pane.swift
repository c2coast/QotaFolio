import CoreGraphics
import Foundation

/// One pane of iTerm2 at one moment: what a tab shows, or one part of a split.
///
/// It is a value. The reader of panes makes it from iTerm2's text area, and the rules read it. `bounds` and
/// `firstCell` are in the space of `WindowRecord.bounds`: points, with the origin at the top left of the primary
/// screen and y growing down.
public nonisolated struct Pane: Equatable, Sendable {
    /// The text area on the screen.
    public let bounds: CGRect
    /// The first visible cell: its origin is where the grid starts, and its size is one cell's.
    public let firstCell: CGRect
    /// The visible rows of the grid, the top row first, one string for each row. A row holds its text as iTerm2
    /// says it, and a blank row is an empty string or spaces.
    public let lines: [String]

    public init(bounds: CGRect, firstCell: CGRect, lines: [String]) {
        self.bounds = bounds
        self.firstCell = firstCell
        self.lines = lines
    }
}
