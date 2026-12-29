// The grip: a clear view over the page that takes every mouse event, so the page gets none. It says which zone a
// press is in, hands the press, the drag and the let-go to the Deck, and shows each zone's cursor. The hide button is
// the grip's own: it shows the button while the pointer is over the Deck, and tells the Deck when a press that began on
// the button is let go on it.
import AppKit
import DeckHost
import DeckWindow
import Foundation
import Kit

/// What the grip hands on. The Deck reads the mouse on the screen itself.
@MainActor
protocol GripHolder: AnyObject {
    /// A press in a zone: one click starts a gesture, two send the Deck home. Never the hide button's.
    func grab(_ zone: Zone, clicks: Int)
    func drag()
    func letGo()
    /// The hide button was pressed.
    func pressHide()
    /// Whether a resize from this zone can still make the Deck smaller.
    func canShrink(from zone: Zone) -> Bool
}

@MainActor
final class Grip: NSView, NSViewToolTipOwner {
    weak var holder: (any GripHolder)?
    /// Whether this Deck can be hidden with its button. One that cannot has none.
    var canHide = false { didSet { placeButton() } }
    var look: Look {
        get { button.look }
        set { button.look = newValue }
    }
    let button = HideButton()
    private var pressed: Zone?
    /// Whether the pointer moved on the Deck and has not left it. The button shows only then. A Deck that comes up under
    /// a still pointer shows no button until the pointer moves, so a click meant for the terminal never hides it.
    private var isUnderPointer = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Always, because the Deck's app is never the active one.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self))
        button.alphaValue = 0
        button.isHidden = true
        button.press = { [weak self] in self?.holder?.pressHide() }
        addSubview(button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("The panel makes its grip in code.") }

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

    /// The zone under an event, in the Deck's own space: its origin at the bottom left, y up. Nil outside the Deck.
    func zone(of event: NSEvent) -> Zone? {
        Zone.at(convert(event.locationInWindow, from: nil), in: bounds.size, hideShows: canHide && isUnderPointer)
    }

    override func mouseDown(with event: NSEvent) {
        let zone = zone(of: event) ?? .move
        if zone == .hide {
            pressed = .hide
            button.isPressed = true
            return
        }
        pressed = event.clickCount >= 2 ? nil : zone
        holder?.grab(zone, clicks: event.clickCount)
        cursor(for: zone).set()
    }

    override func mouseDragged(with event: NSEvent) {
        switch pressed {
        case nil: break
        case .hide: button.isPressed = zone(of: event) == .hide
        default: holder?.drag()
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let began = pressed else { return }
        pressed = nil
        button.isPressed = false
        let ended = zone(of: event)
        if began != .hide { holder?.letGo() } else if ended == .hide { holder?.pressHide() }
        if ended == nil { pointer(isOver: false) }
        setCursor(ended)
    }

    // MARK: - The pointer

    override func mouseMoved(with event: NSEvent) {
        guard pressed == nil else { return }
        pointer(isOver: true)
        setCursor(zone(of: event))
    }

    override func mouseEntered(with event: NSEvent) {
        guard pressed == nil else { return }
        setCursor(zone(of: event))
    }

    override func mouseExited(with event: NSEvent) {
        guard pressed == nil else { return }
        pointer(isOver: false)
        setCursor(nil)
    }

    /// Shows the button while the pointer is over the Deck. It fades, and under less motion it does not.
    func pointer(isOver: Bool) {
        guard isOver != isUnderPointer else { return }
        isUnderPointer = isOver
        NSAnimationContext.runAnimationGroup { context in
            context.duration = look.lessMotion ? 0 : Tokens.Motion.hover.duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            button.animator().alphaValue = isOver ? 1 : 0
        }
    }

    private func setCursor(_ zone: Zone?) {
        (zone.map(cursor) ?? .arrow).set()
    }

    /// An open hand over the Deck and a closed one while it moves, and the arrow on the hide button. At an edge or a
    /// corner, the system's cursor for resizing a window there, pointing outward only when the Deck is at its smallest.
    func cursor(for zone: Zone) -> NSCursor {
        let position: NSCursor.FrameResizePosition
        switch zone {
        case .hide: return .arrow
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

    // MARK: - The button's place

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        placeButton()
    }

    /// Puts the button and its tooltip in its zone's square, or takes both away when the Deck has none. VoiceOver finds
    /// the button there while no pointer shows it.
    private func placeButton() {
        let square = canHide ? Zone.hideSquare(in: bounds.size) : nil
        guard square != (button.isHidden ? nil : button.frame) else { return }
        button.isHidden = square == nil
        removeAllToolTips()
        guard let square else { return }
        button.frame = square
        addToolTip(square, owner: self, userData: nil)
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        HideButton.words
    }
}
