#if DEBUG
import AppKit
import QotaFolioCore
import QotaFolioKit

/// The photographer: what a Debug build does on its own so a script can photograph the app, with
/// nothing pressed on the Mac and nothing taken from its keyboard. The runtime runs it on the stage's
/// edges. The environment says what it does, and these are all its knobs:
///
/// - `QOTAFOLIO_UI_APPEARANCE=dark|light` — the app's own windows wear that appearance, set as the
///   person's own choice, and a backdrop is put behind them: the Sonoma wallpaper's representation, with
///   the real strip drawn on it at the real bar's geometry.
/// - `QOTAFOLIO_UI_STRIP=session|week` — which quantity the batteries are drawn to, as the person's choice.
/// - `QOTAFOLIO_UI_HIDE_NAMES=1` — the person's own blanket is on.
/// - `QOTAFOLIO_UI_OPEN_SETTINGS=<general|accounts|alerts|privacy|updates|about>` — Settings opens on
///   that tab, with no backdrop, which would cover it.
///
/// It prints `QF_PANEL_RESIZE` for every height the panel takes, and `QF_KEY_EVENT` and `QF_MOUSE_EVENT`
/// for every key and mouse button the app receives. The stage posts neither, so such a line is someone at
/// the Mac. The system is never switched: no appearance change, no accessibility setting, no wallpaper.
@MainActor
final class Photographer {
    struct Options {
        var appearance: NSAppearance.Name?
        /// Which quantity the batteries are drawn to, when the photographer says.
        var stripShows: StripShows?
        var namesHiddenByHand = false
        var settingsTab: SettingsTab?

        init(environment: [String: String]) {
            switch environment["QOTAFOLIO_UI_APPEARANCE"] {
            case "dark": appearance = .darkAqua
            case "light": appearance = .aqua
            default: break
            }
            stripShows = environment["QOTAFOLIO_UI_STRIP"].flatMap(StripShows.init(rawValue:))
            namesHiddenByHand = environment["QOTAFOLIO_UI_HIDE_NAMES"] == "1"
            settingsTab = environment["QOTAFOLIO_UI_OPEN_SETTINGS"].flatMap(SettingsTab.init(rawValue:))
        }
    }

    private let options: Options
    private let statusSurface: AppKitStatusItemSurface
    private let statusItem: StatusItemController
    private let settingsPresenter: SettingsWindowPresenter
    private var backdrop: BackdropWindow?
    private var keyMonitor: Any?
    private var mouseMonitor: Any?
    private var resizeObserver: NSObjectProtocol?

    init(
        options: Options,
        statusSurface: AppKitStatusItemSurface,
        statusItem: StatusItemController,
        settingsPresenter: SettingsWindowPresenter,
        privacy: ScreenPrivacy
    ) {
        self.options = options
        self.statusSurface = statusSurface
        self.statusItem = statusItem
        self.settingsPresenter = settingsPresenter
        settingsPresenter.initialTab = options.settingsTab ?? settingsPresenter.initialTab
        privacy.namesHiddenByHand = options.namesHiddenByHand || privacy.namesHiddenByHand
    }

    func start() {
        // Every key the app receives, on record. Nothing on the stage posts one, and the panel never
        // takes the keyboard, so a line here is a keystroke of someone at this Mac that reached the app.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            print("QF_KEY_EVENT code=\(event.keyCode) chars=\(event.characters.map { $0.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ") } ?? "-")")
            fflush(stdout)
            return event
        }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { event in
            let location = event.locationInWindow
            print("QF_MOUSE_EVENT type=\(event.type.rawValue) window=\(event.windowNumber) x=\(Int(location.x)) y=\(Int(location.y))")
            fflush(stdout)
            return event
        }
        // Every height the panel's window takes, on record with its top edge: a card opening is
        // expected to leave a run of heights along one curve with the top edge never moving; a
        // single jump from one height to the next is the window and its content moving on two clocks.
        let startedAt = ProcessInfo.processInfo.systemUptime
        resizeObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: nil, queue: nil) { [weak self] _ in
            // Window notifications are posted on the main thread, where the windows live.
            MainActor.assumeIsolated { self?.tracePanelResize(since: startedAt) }
        }
        guard options.settingsTab != nil || options.appearance != nil else { return }
        // The item's window arrives after launch; give macOS the settling time the surface
        // itself waits for before reading where the batteries landed.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard let self else { return }
            if self.options.settingsTab != nil {
                self.settingsPresenter.present()
            } else if let appearance = self.options.appearance {
                self.showBackdrop(dark: appearance == .darkAqua)
            }
        }
    }

    func stop() {
        if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
        resizeObserver = nil
        for monitor in [keyMonitor, mouseMonitor].compactMap(\.self) { NSEvent.removeMonitor(monitor) }
        (keyMonitor, mouseMonitor) = (nil, nil)
        backdrop?.orderOut(nil)
        backdrop = nil
    }

    // MARK: - The backdrop: the wallpaper with the batteries on it

    /// Puts the Sonoma wallpaper's light or dark representation behind the panel, above the
    /// real menu bar, with the strip drawn where the real item is. The panel's Liquid Glass
    /// samples this window through the window server, so a dark form is a real dark backdrop
    /// and a `.darkAqua` panel — the Mac's appearance is never switched.
    private func showBackdrop(dark: Bool) {
        guard let screen = statusSurface.statusButtonScreenFrame.flatMap(screenContaining) ?? NSScreen.main else { return }
        let stripImage = StatusStripRenderer().image(
            for: statusItem.strip?.batteries ?? [],
            appearance: dark ? .darkAqua : .aqua,
            increaseContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast,
            differentiateWithoutColor: NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor
        )
        let image = Backdrop.image(
            dark: dark,
            screen: screen,
            strip: stripImage,
            at: statusSurface.statusButtonScreenFrame
        )
        let window = BackdropWindow(screen: screen, image: image)
        window.orderFrontRegardless()
        backdrop = window
    }

    private func screenContaining(_ rect: NSRect) -> NSScreen? {
        NSScreen.screens.first { $0.frame.intersects(rect) }
    }

    private var visiblePanel: MenuBarPanel? {
        NSApp.windows.first { $0 is MenuBarPanel && $0.isVisible } as? MenuBarPanel
    }

    private var lastTracedPanelFrame: NSRect?

    /// One `QF_PANEL_RESIZE` line per new panel frame: the time since the runtime started, the
    /// height, and where the top edge is.
    private func tracePanelResize(since startedAt: TimeInterval) {
        guard let panel = visiblePanel else { return }
        let frame = panel.frame
        guard frame != lastTracedPanelFrame else { return }
        lastTracedPanelFrame = frame
        let elapsed = Int((ProcessInfo.processInfo.systemUptime - startedAt) * 1000)
        print("QF_PANEL_RESIZE t=\(elapsed) h=\(Int(frame.height.rounded())) top=\(Int(frame.maxY.rounded()))")
        fflush(stdout)
    }
}

/// The wallpaper with the batteries drawn on it, at the screen's size and scale.
enum Backdrop {
    static let sonoma = URL(fileURLWithPath: "/System/Library/Desktop Pictures/Sonoma.heic")

    static func image(dark: Bool, screen: NSScreen, strip: NSImage, at buttonFrame: NSRect?) -> CGImage? {
        let size = screen.frame.size
        let scale = screen.backingScaleFactor
        guard let context = CGContext(
            data: nil,
            width: Int((size.width * scale).rounded()),
            height: Int((size.height * scale).rounded()),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .high

        if let source = CGImageSourceCreateWithURL(sonoma as CFURL, nil),
           CGImageSourceGetCount(source) >= 2,
           let wallpaper = CGImageSourceCreateImageAtIndex(source, dark ? 1 : 0, nil) {
            // Aspect fill, centred — the way the desktop shows it.
            let imageAspect = CGFloat(wallpaper.width) / CGFloat(wallpaper.height)
            let targetAspect = size.width / size.height
            var drawSize = size
            if imageAspect > targetAspect {
                drawSize.width = size.height * imageAspect
            } else {
                drawSize.height = size.width / imageAspect
            }
            let origin = CGPoint(x: (size.width - drawSize.width) / 2, y: (size.height - drawSize.height) / 2)
            context.draw(wallpaper, in: CGRect(origin: origin, size: drawSize))
        } else {
            context.setFillColor(dark ? CGColor(gray: 0.12, alpha: 1) : CGColor(gray: 0.92, alpha: 1))
            context.fill(CGRect(origin: .zero, size: size))
        }

        if let buttonFrame, let stripImage = strip.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let stripRect = NSRect(
                x: buttonFrame.midX - strip.size.width / 2 - screen.frame.minX,
                y: buttonFrame.midY - strip.size.height / 2 - screen.frame.minY,
                width: strip.size.width,
                height: strip.size.height
            )
            context.draw(stripImage, in: stripRect)
        }
        return context.makeImage()
    }
}

/// The screen-filling window that carries the backdrop. Above every ordinary window and above
/// the real menu bar, so the band is the only thing in the bar; below the panel, which sits at
/// `.popUpMenu`. It ignores the mouse.
final class BackdropWindow: NSWindow {
    init(screen: NSScreen, image: CGImage?) {
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        isOpaque = true
        hasShadow = false
        backgroundColor = .black
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer?.contents = image
        view.layer?.contentsGravity = .resize
        contentView = view
    }
}
#endif
