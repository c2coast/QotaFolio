// The Deck's panel: a window that never becomes key or main and never activates the app, so a click on it is an
// ordinary click and the keyboard stays in the terminal. Regular glass with the slab's tint lies below the page, the
// page's web view lies on it with its clear background, and the grip lies over both, takes every mouse event and holds
// the hide button.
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
        // The Deck's app is never the active one, and AppKit shows no tooltip of an app that is not unless a window asks.
        allowsToolTipsWhenApplicationIsInactive = true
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

    /// Tints the glass as the slab is tinted, in the look's appearance, and gives the hide button the look. The glass
    /// follows the Mac's settings for more contrast and less transparency by itself.
    func tint(for look: Look) {
        let dark = look.scheme == .dark
        appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        glass.tintColor = NSColor(Tokens.Surface.slabTint(dark: dark, increased: look.moreContrast), dark: dark)
        grip.look = look
    }

    /// What the panel draws over the page while the pointer is on a Deck of `size` that can be hidden, at two pixels to
    /// the point and clear elsewhere. It is drawn with no screen, by the panel's own views, for tools/replay.
    public static func overPage(size: CGSize, look: Look) -> CGImage? {
        let panel = Panel(page: NSView())
        panel.tint(for: look)
        panel.setContentSize(size)
        panel.grip.canHide = true
        panel.grip.button.alphaValue = 1
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * DeckHost.pixelsPerPoint, pixelsHigh: Int(size.height) * DeckHost.pixelsPerPoint,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        bitmap.size = size
        panel.grip.cacheDisplay(in: panel.grip.bounds, to: bitmap)
        return bitmap.cgImage
    }
}
