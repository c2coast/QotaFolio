import CoreGraphics
import Foundation
import ITerm2

/// What a Deck is placed against at one moment: its iTerm2 window, or the pane of that window its session runs in.
///
/// A place the owner gives is kept against the anchor's kind, `reference`, and home is the anchor's own: the window's
/// bottom right, or over the rows of the pane. Every frame here has its origin at the bottom left.
public nonisolated enum Anchor: Equatable, Sendable {
    /// The window's frame.
    case window(CGRect)
    /// A pane, in the window list's space, the rows found in its lines, and the primary screen's height, which turns
    /// the pane's bounds into a frame.
    case pane(Pane, rows: AgentRows?, primaryHeight: Double)

    /// Which of the memory's places is kept against this anchor.
    public var reference: DeckMemory.Reference {
        switch self {
        case .window: .window
        case .pane: .pane
        }
    }

    /// The rectangle a place is kept against: the window's frame, or the pane's.
    public var rect: CGRect {
        switch self {
        case let .window(frame): frame
        case let .pane(pane, _, height): pane.cocoaBounds(primaryHeight: height)
        }
    }

    /// The Deck's frame at home, on `screen`, held by the smallest sizes.
    public func home(screen: CGRect, smallest: Smallest) -> CGRect {
        let around = Surroundings(window: rect, screen: screen, smallest: smallest)
        switch self {
        case .window: return Home.place(in: rect).frame(in: around)
        case let .pane(pane, rows, height): return Home.frame(of: pane, rows: rows, primaryHeight: height, in: around)
        }
    }

    /// The place the Deck has at home before the cards grow it, whose size a move of the Deck keeps, so that a Deck
    /// grown for its cards and then moved does not keep the larger size: the window's home place, or the place of the
    /// rows' room against the pane.
    public func homePlace(screen: CGRect) -> Place {
        switch self {
        case .window: Home.place(in: rect)
        case .pane: Place(frame: home(screen: screen, smallest: Smallest(CGSize(width: 1, height: 1))), in: rect) ?? Home.place(in: rect)
        }
    }

    /// The Deck's frame: at `place`, a place kept against this anchor's kind, or at home when there is none.
    public func frame(_ place: Place?, screen: CGRect, smallest: Smallest) -> CGRect {
        guard let place else { return home(screen: screen, smallest: smallest) }
        return place.frame(in: Surroundings(window: rect, screen: screen, smallest: smallest))
    }
}

/// A pane as a Deck last read it, with the rows in its lines and the bounds its window had then.
///
/// Reads come a quarter of a second apart, and a window drag moves the window on every frame. Between two reads the
/// pane follows its window: each edge keeps its distance from the window's edge on that side, and the grid keeps its
/// place from the pane's bottom left, where Claude Code draws the rows. A move is followed exactly. A resize is
/// followed at the pane's edges, and the next read gives the rows as Claude Code draws them again.
public nonisolated struct PaneReading: Equatable, Sendable {
    public let pane: Pane
    public let rows: AgentRows?
    /// The window's bounds at the read, in the window list's space, as the pane's are.
    public let window: CGRect

    public init(pane: Pane, window: CGRect) {
        self.pane = pane
        self.window = window
        rows = AgentRows.find(in: pane.lines)
    }

    /// The anchor when the window's bounds in the window list's space are `now`.
    public func anchor(window now: CGRect, primaryHeight: Double) -> Anchor {
        .pane(following(now), rows: rows, primaryHeight: primaryHeight)
    }

    /// The pane when its window has the bounds `now`.
    func following(_ now: CGRect) -> Pane {
        guard now != window else { return pane }
        let was = pane.bounds, cell = pane.firstCell
        let left = now.minX + (was.minX - window.minX), top = now.minY + (was.minY - window.minY)
        let right = now.maxX - (window.maxX - was.maxX), bottom = now.maxY - (window.maxY - was.maxY)
        let bounds = CGRect(x: left, y: top, width: max(right - left, cell.width), height: max(bottom - top, cell.height))
        return Pane(bounds: bounds, firstCell: cell.offsetBy(dx: left - was.minX, dy: bottom - was.maxY), lines: pane.lines)
    }
}
