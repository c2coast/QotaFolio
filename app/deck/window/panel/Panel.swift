// The Deck's panel: a window that never becomes key or main and never activates the app, so a click on it is an
// ordinary click and the keyboard stays in the terminal. Regular glass with the slab's tint lies below the page, the
// page's web view lies on it with its clear background, and the grip lies over both and takes every mouse event.
import AppKit
import DeckHost
import Foundation
import Kit

@MainActor
public final class Panel: NSPanel {
    let grip = Grip()
    private let glass = NSGlassEffectView()

    init(page: NSView) {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 400, height: 180), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isMovable = false
        becomesKeyOnlyIfNeeded = true
        // Not on every Space: on its window's, which an order relative to that window puts it on, and on iTerm2's own
        // full screen. Mission Control and the window cycle leave it out.
        collectionBehavior = [.fullScreenAuxiliary, .transient, .ignoresCycle]
        acceptsMouseMovedEvents = true

        let root = NSView(frame: CGRect(origin: .zero, size: frame.size))
        root.autoresizesSubviews = true
        // The glass is a sibling below the page, not its content view: as the content view, the web view drew nothing
        // on macOS 27.0.1.
        glass.style = .regular
        glass.cornerRadius = Tokens.DeckWindow.corner
        if #available(macOS 27, *) { glass.effectIsInteractive = false }
        for view in [glass, page, grip] {
            view.frame = root.bounds
            view.autoresizingMask = [.width, .height]
            root.addSubview(view)
        }
        contentView = root
    }

    override public var canBecomeKey: Bool { false }
    override public var canBecomeMain: Bool { false }

    /// Tints the glass as the slab is tinted, in the look's appearance. The glass follows the Mac's settings for more
    /// contrast and less transparency by itself.
    func tint(for look: Look) {
        let dark = look.scheme == .dark
        appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let tint = Tokens.Surface.slabTint(dark: dark, increased: look.moreContrast).parts(dark: dark)
        glass.tintColor = NSColor(srgbRed: tint.red, green: tint.green, blue: tint.blue, alpha: tint.alpha)
    }
}
