#if DEBUG
import AppKit
import QotaFolioCore
import QotaFolioKit

/// The photographer's tools: what a Debug build does on its own so a script can look at the app, drive
/// its keyboard and photograph it, with nothing pressed on the Mac. The runtime runs it on the stage's
/// edges. The environment says what it does:
///
/// - `QOTAFOLIO_UI_APPEARANCE=dark|light` — the app's own windows wear that appearance, set as the
///   person's own choice, and a backdrop is put behind them: the Sonoma wallpaper's representation, with
///   the real strip drawn on it at the real bar's geometry. `QOTAFOLIO_UI_BACKDROP=0` leaves the backdrop
///   out, over the real desktop and the real menu bar.
/// - `QOTAFOLIO_UI_STRIP=session|week` — which quantity the batteries are drawn to, as the person's choice.
/// - `QOTAFOLIO_UI_OPEN_PANEL=1` — the panel opens by itself once the item is placed, and the process
///   prints `QF_PANEL_FRAME` and `QF_CAPTURE_REGION` lines a script can hand to `screencapture`.
/// - `QOTAFOLIO_UI_TOGGLE=<name>@<ms>,<ms>,…` — that card is opened and closed at those times, counted
///   from the panel being up and settled, each printed as `QF_CARD_TOGGLE`.
/// - `QOTAFOLIO_UI_KEYS=down,down,return` — once the panel is open, these keys are posted to the
///   application's event queue, so the keyboard walk is the real one. Only with keys does the panel take
///   the keyboard; otherwise it is ordered front without becoming key, so nobody's typing is swallowed.
///   Every key it receives prints as `QF_KEY_EVENT`, and every mouse button event as `QF_MOUSE_EVENT`.
/// - `QOTAFOLIO_UI_KEY_WINDOW=1` — the panel takes the keyboard as it does for a person, with no keys posted.
/// - `QOTAFOLIO_UI_HIDE_NAMES=1` — the person's own blanket is on. `QOTAFOLIO_UI_SCREEN_SHARED=1` — the
///   probe reports a watched screen. `QOTAFOLIO_UI_NO_PROBE=1` — a Mac with no probe.
///   `QOTAFOLIO_UI_REAL_PROBE=1` — the real SkyLight probe, printing `QF_PROBE` once and
///   `QF_SCREEN_WATCHED` on every change.
/// - `QOTAFOLIO_UI_PLACEMENT=hidden` — the panel is told macOS refused the item.
/// - `QOTAFOLIO_UI_OPEN_SETTINGS=<general|accounts|alerts|privacy|updates|about>` — opens Settings on that
///   tab and prints `QF_SETTINGS_REGION`, with the window's number.
///
/// Three more knobs are read where they act, in any Debug build: `QOTAFOLIO_UI_EXPANDED=<name>` and
/// `QOTAFOLIO_UI_HOVER=<name>` open or hover that card when the list is built, and
/// `QOTAFOLIO_UI_ACCOMMODATIONS=…` turns on accommodation forms for this process, as `DebugAccommodations` says.
///
/// Every panel height prints as `QF_PANEL_RESIZE`. The system is never switched: no appearance change,
/// no accessibility setting, no wallpaper.
@MainActor
final class Photographer {
    struct Options {
        var appearance: NSAppearance.Name?
        /// Which quantity the batteries are drawn to, when the photographer says.
        var stripShows: StripShows?
        var opensPanel = false
        var keys: [Key] = []
        var takesKeyboardFocus = false
        var namesHiddenByHand = false
        var screenShared = false
        var probeAvailable = true
        var realProbe = false
        var placementHidden = false
        var settingsTab: SettingsTab?
        /// The card toggled, and when — milliseconds from the panel being up and settled.
        var cardToggle: (accountName: String, times: [Int])?
        /// Whether the wallpaper backdrop is put up behind the app.
        var showsBackdrop = true

        init(environment: [String: String]) {
            switch environment["QOTAFOLIO_UI_APPEARANCE"] {
            case "dark": appearance = .darkAqua
            case "light": appearance = .aqua
            default: break
            }
            stripShows = environment["QOTAFOLIO_UI_STRIP"].flatMap(StripShows.init(rawValue:))
            opensPanel = environment["QOTAFOLIO_UI_OPEN_PANEL"] == "1"
            keys = environment["QOTAFOLIO_UI_KEYS", default: ""]
                .split(separator: ",")
                .compactMap { Key(rawValue: $0.trimmingCharacters(in: .whitespaces)) }
            takesKeyboardFocus = !keys.isEmpty || environment["QOTAFOLIO_UI_KEY_WINDOW"] == "1"
            namesHiddenByHand = environment["QOTAFOLIO_UI_HIDE_NAMES"] == "1"
            screenShared = environment["QOTAFOLIO_UI_SCREEN_SHARED"] == "1"
            probeAvailable = environment["QOTAFOLIO_UI_NO_PROBE"] != "1"
            realProbe = environment["QOTAFOLIO_UI_REAL_PROBE"] == "1"
            placementHidden = environment["QOTAFOLIO_UI_PLACEMENT"] == "hidden"
            settingsTab = environment["QOTAFOLIO_UI_OPEN_SETTINGS"].flatMap(SettingsTab.init(rawValue:))
            cardToggle = Self.cardToggle(from: environment["QOTAFOLIO_UI_TOGGLE"])
            showsBackdrop = environment["QOTAFOLIO_UI_BACKDROP"] != "0"
        }

        /// `<account name>@<ms>,<ms>,…` — the card, and the times at which it is toggled, counted
        /// from the panel being up and settled. Without times it is toggled once, a second in.
        private static func cardToggle(from value: String?) -> (accountName: String, times: [Int])? {
            guard let value, !value.isEmpty else { return nil }
            let parts = value.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
            let name = parts[0].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            let times = parts.count > 1
                ? parts[1].split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                : []
            return (name, times.isEmpty ? [1000] : times.sorted())
        }
    }

    /// A key the photographer can send: the same code and characters the keyboard would.
    enum Key: String {
        case down, up, `return`, space, escape, tab

        var keyCode: UInt16 {
            switch self {
            case .down: 125
            case .up: 126
            case .return: 36
            case .space: 49
            case .escape: 53
            case .tab: 48
            }
        }

        var characters: String {
            switch self {
            case .down: String(UnicodeScalar(NSDownArrowFunctionKey)!)
            case .up: String(UnicodeScalar(NSUpArrowFunctionKey)!)
            case .return: "\r"
            case .space: " "
            case .escape: "\u{1B}"
            case .tab: "\t"
            }
        }
    }

    private let options: Options
    private let statusSurface: AppKitStatusItemSurface
    private let statusItem: StatusItemController
    private let settingsPresenter: SettingsWindowPresenter
    private let privacy: ScreenPrivacy
    private let glassFrame: () -> NSRect?
    private var backdrop: BackdropWindow?
    private var keyMonitor: Any?
    private var mouseMonitor: Any?
    private var resizeObserver: NSObjectProtocol?

    /// `glassFrame` is where the panel's glass is drawn, which the capture region is measured from.
    init(
        options: Options,
        statusSurface: AppKitStatusItemSurface,
        statusItem: StatusItemController,
        settingsPresenter: SettingsWindowPresenter,
        privacy: ScreenPrivacy,
        glassFrame: @escaping () -> NSRect?
    ) {
        self.options = options
        self.statusSurface = statusSurface
        self.statusItem = statusItem
        self.settingsPresenter = settingsPresenter
        self.privacy = privacy
        self.glassFrame = glassFrame
        settingsPresenter.initialTab = options.settingsTab ?? settingsPresenter.initialTab
        privacy.namesHiddenByHand = options.namesHiddenByHand || privacy.namesHiddenByHand
    }

    func start() {
        // Every key the panel receives while it is up, on record: a keyboard walk is expected
        // to appear here, a stranger's keystroke is not.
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
        if options.realProbe {
            print("QF_PROBE available=\(privacy.automaticFormIsAvailable) watched=\(privacy.screenIsWatched)")
            fflush(stdout)
            watchTheBlanket()
        }
        if let tab = options.settingsTab {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                guard let self else { return }
                self.settingsPresenter.initialTab = tab
                self.settingsPresenter.present()
                try? await Task.sleep(for: .milliseconds(900))
                self.printSettingsRegion()
            }
            return
        }
        guard options.appearance != nil || options.opensPanel else { return }
        // The item's window arrives after launch; give macOS the settling time the surface
        // itself waits for before reading where the batteries landed.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard let self else { return }
            if let appearance = self.options.appearance, self.options.showsBackdrop {
                self.showBackdrop(dark: appearance == .darkAqua)
            }
            guard self.options.opensPanel else { return }
            try? await Task.sleep(for: .milliseconds(200))
            self.statusItem.showPanel()
            try? await Task.sleep(for: .milliseconds(900))
            await self.sendKeys()
            self.printCaptureRegion()
            await self.runCardToggles()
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

    /// Opens and closes a card on the clock the photographer asked for, so the panel's one motion can be
    /// watched — and recorded — without a pointer or a keystroke on this Mac.
    private func runCardToggles() async {
        guard let toggle = options.cardToggle else { return }
        var elapsed = 0
        for time in toggle.times {
            try? await Task.sleep(for: .milliseconds(max(0, time - elapsed)))
            elapsed = max(elapsed, time)
            DebugCardToggle.post(accountNamed: toggle.accountName)
            print("QF_CARD_TOGGLE t=\(elapsed) name=\(toggle.accountName)")
            fflush(stdout)
        }
    }

    // MARK: - The backdrop: the wallpaper with the batteries on it

    /// Puts the Sonoma wallpaper's light or dark representation behind the panel, above the
    /// real menu bar, with the strip drawn where the real item is. The panel's Liquid Glass
    /// samples this window through the window server, so a dark form is a real dark backdrop
    /// and a `.darkAqua` panel — the Mac's appearance is never switched.
    private func showBackdrop(dark: Bool) {
        guard let screen = statusSurface.statusButtonScreenFrame.flatMap(screenContaining) ?? NSScreen.main else { return }
        let accommodations = DebugAccommodations()
        let stripImage = StatusStripRenderer().image(
            for: statusItem.strip?.batteries ?? [],
            appearance: dark ? .darkAqua : .aqua,
            increaseContrast: accommodations.increaseContrast,
            differentiateWithoutColor: accommodations.differentiateWithoutColor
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

    /// Prints every change of the automatic blanket, so a shell that starts a screen recording
    /// can read the flag flip on and off in this process's log.
    private func watchTheBlanket() {
        withObservationTracking {
            _ = privacy.screenIsWatched
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                print("QF_SCREEN_WATCHED \(self.privacy.screenIsWatched)")
                fflush(stdout)
                self.watchTheBlanket()
            }
        }
    }

    /// Where the Settings window is, for a script to photograph it — the same coordinates as
    /// `printCaptureRegion`, 24 pt of air on every side.
    private func printSettingsRegion() {
        guard let window = NSApp.windows.first(where: { $0.title.contains("Settings") && $0.isVisible }),
              let primary = NSScreen.screens.first
        else {
            print("QF_SETTINGS_FRAME none")
            fflush(stdout)
            return
        }
        let frame = window.frame
        let screen = screenContaining(frame) ?? primary
        let margin: CGFloat = 24
        let x = max(screen.frame.minX, frame.minX - margin)
        let right = min(screen.frame.maxX, frame.maxX + margin)
        let top = max(screen.frame.minY, screen.frame.maxY - frame.maxY - margin)
        let bottom = min(screen.frame.maxY, screen.frame.maxY - frame.minY + margin)
        let originX = Int(x - primary.frame.minX)
        let originY = Int(primary.frame.maxY - screen.frame.maxY + top)
        // The window number as well, for the same reason the panel prints one: a Settings window
        // is an ordinary window, so it sits under whatever application is active, and only
        // `screencapture -l<number>` can photograph it without taking the keyboard off somebody.
        print("QF_SETTINGS_REGION \(originX),\(originY),\(Int(right - x)),\(Int(bottom - top)) win=\(window.windowNumber)")
        fflush(stdout)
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

    // MARK: - The keyboard walk

    /// Posts each requested key as a key-down/key-up pair, a quarter of a second apart, to the
    /// application's event queue — the path a real keystroke takes, so the app's current event
    /// is a key event and focus shows itself the way it does for a typist.
    private func sendKeys() async {
        guard !options.keys.isEmpty, let panel = visiblePanel else { return }
        for key in options.keys {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                guard let event = NSEvent.keyEvent(
                    with: type,
                    location: .zero,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber,
                    context: nil,
                    characters: key.characters,
                    charactersIgnoringModifiers: key.characters,
                    isARepeat: false,
                    keyCode: key.keyCode
                ) else { continue }
                NSApp.postEvent(event, atStart: false)
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        print("QF_KEYS \(options.keys.map(\.rawValue).joined(separator: ",")) key=\(panel.isKeyWindow)")
        fflush(stdout)
    }

    /// Where the panel is, for a script to photograph it. `screencapture -R` takes top-left
    /// points on the primary display's coordinate space; the region runs from the top of the
    /// screen (so the batteries are in the picture) to 24 pt below the panel, 40 pt either side.
    private func printCaptureRegion() {
        guard let panel = NSApp.windows.first(where: { $0 is MenuBarPanel && $0.isVisible }),
              let primary = NSScreen.screens.first
        else {
            print("QF_PANEL_FRAME none")
            fflush(stdout)
            return
        }
        let frame = panel.frame
        // The slab is where the region is measured from, and neither rectangle is the picture.
        // The window is the room the panel was given: it stands still at the full height the panel
        // is allowed while the glass moves inside it, and it carries the shadow's room on every
        // side, so framing on the window carries bare desktop either side and cuts the room under
        // the panel. The slab on its own is the other mistake — the glass's shadow falls *outside*
        // the slab, about thirty points of it at the sides and forty below, so a region hugging
        // the slab would cut the shadow off. What a picture of this panel wants is the slab, the
        // air its shadow falls into, and a little clean desktop past that.
        let drawn = glassFrame() ?? frame
        let screen = screenContaining(frame) ?? primary
        let air: CGFloat = 8
        let margin = PanelLayout.shadowRoom.side + air
        let x = max(screen.frame.minX, drawn.minX - margin)
        let right = min(screen.frame.maxX, drawn.maxX + margin)
        let bottom = min(
            screen.frame.maxY,
            (screen.frame.maxY - drawn.minY) + PanelLayout.shadowRoom.bottom + air
        )
        // Top-left coordinates, relative to the primary display's top-left corner.
        let originX = Int(x - primary.frame.minX)
        let originY = Int(primary.frame.maxY - screen.frame.maxY)
        // The window number as well, so a recording can be taken of this panel alone
        // (`screencapture -l<number>`) on a Mac where another build of the app is also on screen.
        print("QF_PANEL_FRAME \(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width)),\(Int(frame.height)) win=\(panel.windowNumber)")
        print("QF_CAPTURE_REGION \(originX),\(originY),\(Int(right - x)),\(Int(bottom))")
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
