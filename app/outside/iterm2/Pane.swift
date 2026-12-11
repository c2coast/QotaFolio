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
    /// The visible rows of the grid, the top row first, one string for each row, so that there are as many strings
    /// as the grid has rows. A blank row is an empty string or spaces, and a cell that nothing wrote is a space.
    /// A `Character` of a row is one cell, so its offset in the row is its column, and a wide character is followed
    /// by a space for its second cell: iTerm2's text holds a NUL there, which the reader makes a space.
    /// The array is empty when iTerm2's text cannot be told into rows exactly, as
    /// when a line wraps: `bounds` and `firstCell` still hold.
    public let lines: [String]

    public init(bounds: CGRect, firstCell: CGRect, lines: [String]) {
        self.bounds = bounds
        self.firstCell = firstCell
        self.lines = lines
    }
}
