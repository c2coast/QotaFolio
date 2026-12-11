// The grip: a clear view over the page that takes every mouse event, so the page gets none. It says which zone a
// press is in, hands the press, the drag and the let-go to the Deck, and shows each zone's cursor.
import AppKit
import DeckWindow
import Foundation

/// What the grip hands on. The Deck reads the mouse on the screen itself.
@MainActor
protocol GripHolder: AnyObject {
    /// A press in a zone: one click starts a gesture, two send the Deck home.
    func grab(_ zone: Zone, clicks: Int)
    func drag()
    func letGo()
    /// Whether a resize from this zone can still make the Deck smaller.
    func canShrink(from zone: Zone) -> Bool
}

@MainActor
final class Grip: NSView {
    weak var holder: (any GripHolder)?
    private var pressed: Zone?

    /// Every point of the Deck is the grip's, so no event reaches the page under it. The test is AppKit's own, so the
    /// grip takes each point its superview takes, at the edges too.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        return NSMouseInRect(convert(point, from: superview), bounds, isFlipped) ? self : nil
    }

    /// The first click on the Deck, while iTerm2 is the active app, is a press and not a click that brings the window
    /// forward: the panel never becomes key, so nothing is brought forward anyway.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var isFlipped: Bool { false }

    /// The zone under an event, in the Deck's own space: its origin at the bottom left, y up.
    func zone(of event: NSEvent) -> Zone {
        Zone.at(convert(event.locationInWindow, from: nil), in: bounds.size) ?? .move
    }

    override func mouseDown(with event: NSEvent) {
        let zone = zone(of: event)
        pressed = event.clickCount >= 2 ? nil : zone
        holder?.grab(zone, clicks: event.clickCount)
        cursor(for: zone).set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard pressed != nil else { return }
        holder?.drag()
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed != nil else { return }
        pressed = nil
        holder?.letGo()
        cursor(for: zone(of: event)).set()
    }

    // MARK: - The cursor

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        // Always, because the Deck's app is never the active one.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        guard pressed == nil else { return }
        cursor(for: zone(of: event)).set()
    }

    override func mouseEntered(with event: NSEvent) {
        cursor(for: zone(of: event)).set()
    }

    override func mouseExited(with event: NSEvent) {
        guard pressed == nil else { return }
        NSCursor.arrow.set()
    }

    /// An open hand over the Deck and a closed one while it moves. At an edge or a corner, the system's cursor for
    /// resizing a window there, pointing outward only when the Deck is at its smallest.
    func cursor(for zone: Zone) -> NSCursor {
        let position: NSCursor.FrameResizePosition
        switch zone {
        case .move: return pressed == .move ? .closedHand : .openHand
        case .left: position = .left
        case .right: position = .right
        case .bottom: position = .bottom
        case .top: position = .top
        case .bottomLeft: position = .bottomLeft
        case .bottomRight: position = .bottomRight
        case .topLeft: position = .topLeft
        case .topRight: position = .topRight
        }
        return .frameResize(position: position, directions: holder?.canShrink(from: zone) == false ? .outward : .all)
    }
}
