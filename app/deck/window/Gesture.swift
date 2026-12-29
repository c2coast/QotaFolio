import CoreGraphics
import Foundation
import Kit

/// What a press on the Deck does: the whole Deck moves it, a band along each edge resizes that edge, a square in each
/// corner resizes both edges, and the hide button's square hides it. A flat list of ten, so a zone that cannot happen
/// cannot be written.
public nonisolated enum Zone: Equatable, Sendable, CaseIterable {
    /// The hide button. A press here starts no `Gesture`: it hides the Deck when it is let go here too.
    case hide
    case move
    case left, right, bottom, top
    case bottomLeft, bottomRight, topLeft, topRight

    /// The width of the band along an edge, and the side of the square in a corner.
    public static let edgeBand: Double = 6
    public static let cornerSquare: Double = 16

    /// The hide button's square in a Deck of `size`, in the Deck's own space: at the top left, against the left edge's
    /// band and under the top left corner's square. There it takes no point from a resize, and lies beside the first
    /// card's name more than on it. Nil in a Deck too small to hold it clear of every band and corner, which is one
    /// narrower than 28 points or shorter than 48: such a Deck keeps its resizes and has no button. No Deck on screen
    /// is that small, because its smallest cards are 92 by 46 in a grid with 8 around it.
    public static func hideSquare(in size: CGSize) -> CGRect? {
        let clear = CGRect(origin: .zero, size: size).insetBy(dx: edgeBand, dy: cornerSquare)
        let side = Tokens.DeckWindow.hideSize
        let square = CGRect(x: edgeBand, y: size.height - cornerSquare - side, width: side, height: side)
        return clear.contains(square) ? square : nil
    }

    /// The zone under a point in the Deck, which is `size` big. The point is in the Deck's own space: its origin at
    /// the Deck's bottom left, y growing up. A point outside the Deck is in no zone. `hideShows` says whether the hide
    /// button is on the Deck now: a press where a person sees no button is a press on the Deck.
    public static func at(_ point: CGPoint, in size: CGSize, hideShows: Bool) -> Zone? {
        guard point.x >= 0, point.y >= 0, point.x <= size.width, point.y <= size.height else { return nil }
        func side(_ p: Double, _ length: Double, _ band: Double) -> (low: Bool, high: Bool) {
            let low = p < band && p <= length - p
            return (low, !low && length - p < band)
        }
        let cx = side(point.x, size.width, cornerSquare), cy = side(point.y, size.height, cornerSquare)
        let ex = side(point.x, size.width, edgeBand), ey = side(point.y, size.height, edgeBand)
        let corner = (cx.low || cx.high) && (cy.low || cy.high)
        let (x, y) = corner ? (cx, cy) : (ex, ey)
        switch (x.low, x.high, y.low, y.high) {
        case (true, _, true, _): return .bottomLeft
        case (true, _, _, true): return .topLeft
        case (_, true, true, _): return .bottomRight
        case (_, true, _, true): return .topRight
        case (true, _, _, _): return .left
        case (_, true, _, _): return .right
        case (_, _, true, _): return .bottom
        case (_, _, _, true): return .top
        default: return hideShows && hideSquare(in: size)?.contains(point) == true ? .hide : .move
        }
    }

    /// Which way the zone pulls on the width: -1 the left edge, 1 the right edge, 0 neither.
    public var xSide: Int {
        switch self {
        case .left, .bottomLeft, .topLeft: -1
        case .right, .bottomRight, .topRight: 1
        default: 0
        }
    }

    /// Which way the zone pulls on the height: -1 the bottom edge, 1 the top edge, 0 neither.
    public var ySide: Int {
        switch self {
        case .bottom, .bottomLeft, .bottomRight: -1
        case .top, .topLeft, .topRight: 1
        default: 0
        }
    }
}

/// A press and drag on the Deck, from the mouse-down. The Deck tracks the mouse one to one from the point it was
/// grabbed at: the mouse is `mouse` on the screen, and the Deck's frame was `start`.
public nonisolated struct Gesture: Equatable, Sendable {
    public let zone: Zone
    public let mouse: CGPoint
    public let start: CGRect

    public init(zone: Zone, mouse: CGPoint, start: CGRect) {
        self.zone = zone
        self.mouse = mouse
        self.start = start
    }

    /// The Deck's frame when the mouse is at `now`. A move shifts the frame by the mouse's. A resize moves the
    /// edges the zone names by the mouse's, keeps the opposite edges where they were, and stops at the smallest
    /// allowed size with no give.
    public func frame(mouse now: CGPoint, smallest: Smallest) -> CGRect {
        let dx = now.x - mouse.x, dy = now.y - mouse.y
        if zone == .move { return start.offsetBy(dx: dx, dy: dy) }
        var free: Smallest.Axes = []
        if zone.xSide != 0 { free.insert(.width) }
        if zone.ySide != 0 { free.insert(.height) }
        let size = smallest.clamped(
            CGSize(width: start.width + Double(zone.xSide) * dx, height: start.height + Double(zone.ySide) * dy),
            free: free)
        return CGRect(
            x: zone.xSide < 0 ? start.maxX - size.width : start.minX,
            y: zone.ySide < 0 ? start.maxY - size.height : start.minY,
            width: size.width,
            height: size.height)
    }

    /// The place to keep when the mouse is let go with the Deck at `frame`: nil when it settles at home, the frame
    /// `home` that is in force, so the memory forgets its place. The place is kept against `surroundings.window`, the
    /// window or the pane. `current` is the place the Deck had, which a move keeps the size of, so that a Deck grown
    /// for its cards and then moved does not store the larger size. A resize stores the size it ends with.
    public func place(letGoAt frame: CGRect, in surroundings: Surroundings, home: CGRect, current: Place) -> Place? {
        if Home.snaps(frame, home: home) { return nil }
        guard let at = Place(frame: frame, in: surroundings.window) else { return nil }
        guard zone == .move else { return at }
        return Place(dx: at.dx, dy: at.dy, width: current.width, height: current.height)
    }
}
