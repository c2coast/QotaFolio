import CoreGraphics
import Foundation
import Kit

/// What a press on the Deck does: the whole Deck moves it, a band along each edge resizes that edge, a square in each
/// corner resizes both edges, and the hide button, while it shows, takes the top right corner's place and hides it. A flat
/// list of ten, so a zone that cannot happen cannot be written.
public nonisolated enum Zone: Equatable, Sendable, CaseIterable {
    /// The hide button. A press here starts no `Gesture`: it hides the Deck when it is let go here too.
    case hide
    case move
    case left, right, bottom, top
    case bottomLeft, bottomRight, topLeft, topRight

    /// The width of the band along an edge, and the side of the square in a corner.
    public static let edgeBand: Double = 6
    public static let cornerSquare: Double = 16

    /// How far the hide button's square lies from the Deck's top edge and from its right edge: the least whole number
    /// of points at which the disc in it lies inside the glass's round corner. The corner is an arc of radius R, and the
    /// disc has radius r. The disc touches the arc from inside when their centres are R - r apart, on the corner's
    /// diagonal, so by (R - r) / √2 along each edge. The disc's edge is then R - r - (R - r) / √2 from the Deck's. With
    /// R 18 and r 8 that is 10 - 7.07 = 2.93, so 3.
    static let hideInset: Double = {
        let apart = Tokens.DeckWindow.corner - Tokens.DeckWindow.hideSize / 2
        return (apart - apart / 2.0.squareRoot()).rounded(.up)
    }()

    /// The hide button's square in a Deck of `size`, in the Deck's own space: in the top right corner, inside the
    /// glass's round corner. Nil in a Deck where it would reach the square of another corner, which is one narrower or
    /// shorter than 35 points, the inset of 3, the button's 16 and the corner's 16: such a Deck has no button, and
    /// resizes from all four corners. No Deck on screen is that small, because its smallest cards are 92 by 46 in a
    /// grid with 8 around it.
    public static func hideSquare(in size: CGSize) -> CGRect? {
        let side = Tokens.DeckWindow.hideSize
        let square = CGRect(x: size.width - hideInset - side, y: size.height - hideInset - side, width: side, height: side)
        return square.minX >= cornerSquare && square.minY >= cornerSquare ? square : nil
    }

    /// The zone under a point in the Deck, which is `size` big. The point is in the Deck's own space: its origin at
    /// the Deck's bottom left, y growing up. A point outside the Deck is in no zone. `hideShows` says whether the hide
    /// button is on the Deck now: a press where a person sees no button is a press on the Deck.
    ///
    /// While the button shows, the top right corner has no square that resizes both edges. The button's square hides
    /// the Deck. What is left of the corner's square is a strip 3 wide along the top edge and one along the right edge,
    /// both inside the edges' bands, and a point there resizes the edge it is nearer to, or the top edge when it is as
    /// near to both. So each band runs on past the button to the corner, and every other point is as without the button.
    public static func at(_ point: CGPoint, in size: CGSize, hideShows: Bool) -> Zone? {
        guard point.x >= 0, point.y >= 0, point.x <= size.width, point.y <= size.height else { return nil }
        if hideShows, let button = hideSquare(in: size) {
            if button.contains(point) { return .hide }
            let toRight = size.width - point.x, toTop = size.height - point.y
            if toRight < cornerSquare, toTop < cornerSquare { return toRight < toTop ? .right : .top }
        }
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
        default: return .move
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
