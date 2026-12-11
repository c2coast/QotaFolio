import CoreGraphics
import Foundation
import ITerm2

public nonisolated extension Pane {
    /// The pane's text area as a frame with its origin at the bottom left of the primary screen, which is
    /// `primaryHeight` tall: the pane's bounds, flipped as `WindowRecord.cocoaFrame` flips a window's.
    func cocoaBounds(primaryHeight: Double) -> CGRect {
        CGRect(x: bounds.minX, y: primaryHeight - bounds.minY - bounds.height, width: bounds.width, height: bounds.height)
    }
}

/// Home for a pane: the Deck over the times and tokens at the right end of the agent rows.
///
/// The Deck's right edge is the pane's. Its bottom is the bottom of the rows' last row and its top is the top of the
/// main row, so that the cards cover the times and tokens and leave the names and the line the owner types on free.
/// Its left edge is two cells past the longest name. A pane with no rows has the Deck at its bottom right, at the
/// shortest size that the pane's width holds.
public nonisolated extension Home {
    /// The cells between the longest name and the Deck's left edge.
    static let nameGap: Int = 2

    /// The Deck's frame at home over `pane`, in `surroundings`, whose `window` the frame does not read: the pane
    /// says where the Deck is. `primaryHeight` is the primary screen's, for the flip from the window list's space.
    ///
    /// The smallest sizes hold the frame, and when the cards need more than the room gives, something gives way, in
    /// this order. First the Deck grows upward, over the blank row, the mode line and any status lines, which is free.
    /// Next, when the cards would be taller than the prompt's lower rule allows, the Deck grows leftward over the
    /// names, because his words are that the times and tokens may be covered and the names stay, and the names give
    /// way only when the cards cannot be read in the room right of them. The rule stays free even when the narrowest
    /// size short enough is wider than the pane, which only a pane of fewer than about 45 columns meets with six cards.
    /// Last, when every allowed size is taller than the rule allows, the cards win and the Deck covers the rule, at
    /// the shortest allowed size that the pane's width holds: a Deck that cannot be read helps no one. The frame is
    /// then kept on the screen, as `Place.frame` keeps one.
    static func frame(of pane: Pane, rows: AgentRows?, primaryHeight: Double, in surroundings: Surroundings) -> CGRect {
        let bounds = pane.cocoaBounds(primaryHeight: primaryHeight)
        let cell = pane.firstCell
        let screen = surroundings.screen
        guard let rows else {
            let size = shortest(within: bounds.width - 2 * margin, smallest: surroundings.smallest)
            return kept(CGRect(x: bounds.maxX - margin - size.width, y: bounds.minY + margin, width: size.width, height: size.height), on: screen)
        }
        // The top edge of a line, with the origin at the bottom left.
        func edge(_ line: Int) -> Double { primaryHeight - cell.minY - Double(line) * cell.height }
        let right = bounds.maxX
        let bottom = edge(rows.last + 1)
        let room = CGSize(width: max(right - (cell.minX + Double(rows.namesEnd + nameGap) * cell.width), 1), height: edge(rows.first) - bottom)
        let size = sized(room: room, tallest: edge(rows.rule + 1) - bottom, paneWidth: bounds.width, smallest: surroundings.smallest)
        return kept(CGRect(x: right - size.width, y: bottom, width: size.width, height: size.height), on: screen)
    }

    /// A frame no wider or taller than the screen, and not past an edge of it.
    private static func kept(_ frame: CGRect, on screen: CGRect) -> CGRect {
        let width = min(frame.width, screen.width), height = min(frame.height, screen.height)
        return CGRect(
            x: min(max(frame.minX + frame.width - width, screen.minX), screen.maxX - width),
            y: min(max(frame.minY, screen.minY), screen.maxY - height),
            width: width,
            height: height)
    }

    /// The shortest allowed size that is no wider than `width`, or the narrowest when none is.
    private static func shortest(within width: Double, smallest: Smallest) -> CGSize {
        smallest.corners.last { $0.width <= width } ?? smallest.corners[0]
    }

    /// The size the Deck takes in a room that has the width and height of `room`, no taller than `tallest` when
    /// the cards allow, in the order that `frame(of:rows:primaryHeight:in:)` says.
    private static func sized(room: CGSize, tallest: Double, paneWidth: Double, smallest: Smallest) -> CGSize {
        let corners = smallest.corners
        // The room's width, and the least height that an allowed size of that width has.
        if let corner = corners.last(where: { $0.width <= room.width }), max(room.height, corner.height) <= tallest {
            return CGSize(width: room.width, height: max(room.height, corner.height))
        }
        // The narrowest corner that is short enough: the corners run from the narrowest, the tallest, to the widest.
        if let corner = corners.first(where: { $0.height <= tallest }) {
            return CGSize(width: max(room.width, corner.width), height: max(room.height, corner.height))
        }
        let corner = shortest(within: paneWidth, smallest: smallest)
        return CGSize(width: max(room.width, corner.width), height: max(room.height, corner.height))
    }

    /// Whether a frame dropped here lies within the snap of `home`, a home frame of a pane or of a window, so that
    /// it settles there and the memory forgets its place.
    static func snaps(_ frame: CGRect, home: CGRect) -> Bool {
        abs(frame.midX - home.midX) < snap && abs(frame.minY - home.minY) < snap
            && abs(frame.width - home.width) < snap && abs(frame.height - home.height) < snap
    }
}
