import AppKit
import Kit

/// QotaFolio's item in the menu bar, as it draws the batteries, hears the clicks on them and follows where macOS puts it.
/// `StatusItemController` makes the strip that it draws. What it does to the Mac is the functions of `StatusItemMac`, and what
/// a click or a frame means is a value in app/views/menubar/.
@MainActor public final class AppKitStatusItemSurface: NSObject, NSMenuDelegate {
    /// What the item does to the Mac. The bench of `tools/signin-places` hands in its own. The item's controller asks it for the time
    /// and for a wake.
    let mac: StatusItemMac
    private let statusItem: StatusItemMac.Item
    private let rightClickMenu: NSMenu
    public weak var panel: MenuBarPanelController?

    private let renderer: StatusStripRenderer
    private let appearanceProbe: EffectiveAppearanceProbe
    /// The strip that the item last drew, and the look of the bar that it drew it for.
    public private(set) var strip: Strip?
    private var look: MenuBarAppearance?
    private var placementSettleWait: Any?
    /// Called when the answer to `placement` may have changed, which is when the item's window has come, moved, taken another
    /// size or gone, and then held still, and never on a schedule this app controls.
    var onPlacementChange: (() -> Void)?

    /// How long the item's window must hold still before its frame is taken as an answer.
    ///
    /// Measured on this Mac: while macOS places an accepted item its window passes through
    /// origin (0, −22) at height 22 — which is exactly the shape a REFUSED item has on
    /// another Mac — then (1401, 870) at height 30, then (0, −15), and settles at (739, 870). The
    /// whole dance takes about 120 ms. Any single frame read during it is a coin toss, so
    /// the question is only asked of a window that has stopped moving. A quarter of a second
    /// is twice the observed settling time and far below anything a person notices.
    static let placementSettleInterval: TimeInterval = 0.25

    public init(rightClickMenu: NSMenu, mac: StatusItemMac) {
        self.mac = mac
        self.statusItem = mac.item()
        self.rightClickMenu = rightClickMenu
        self.renderer = StatusStripRenderer()
        self.appearanceProbe = EffectiveAppearanceProbe(frame: .zero)
        super.init()

        // Derived from the bundle identifier, so the name AppKit writes the position under and
        // the preferences domain "Uninstall QotaFolio…" empties can never drift apart.
        statusItem.setName(AppIdentity.current.statusItemAutosaveName)
        statusItem.setIsVisible(true)

        if let button = statusItem.button() {
            button.title = ""
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
            button.target = self
            button.action = #selector(statusButtonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("QotaFolio")
            button.setAccessibilityHelp("Open QotaFolio remaining quota")
            button.setAccessibilityIdentifier(AXIdentifiers.statusItem)

            appearanceProbe.frame = button.bounds
            appearanceProbe.autoresizingMask = [.width, .height]
            appearanceProbe.onAppearanceChange = { [weak self] in
                self?.draw()
            }
            appearanceProbe.onWindowChange = { [weak self] in
                self?.watchPlacement()
            }
            button.addSubview(appearanceProbe, positioned: .below, relativeTo: nil)
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(accessibilityDisplayOptionsChanged(_:)),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )
    }

    /// The only truth about ink polarity, and only once the item is placed: the menu bar on
    /// macOS 26 is transparent and follows the wallpaper, so `NSApp.effectiveAppearance`
    /// answers a different question.
    var currentAppearance: MenuBarAppearance {
        guard let button = statusItem.button() else { return .aqua }
        let match = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
        return match == .darkAqua ? .darkAqua : .aqua
    }

    /// Whether macOS actually put the item on the bar. It is read from the item's window, which does not exist until macOS has made
    /// it, after the item has drawn its first strip.
    var placement: MenuBarPlacement {
        menuBarPlacement(ofStatusItemWindowFrame: statusItem.button()?.window?.frame)
    }

    /// Where the batteries are on screen, in screen coordinates, once macOS has placed the item.
    /// The photographer draws its backdrop's strip here so a photograph shows the real bar's
    /// geometry.
    public var statusButtonScreenFrame: NSRect? {
        guard let button = statusItem.button(), let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    /// The window frame `placement` was read from, for the two log lines that record it.
    var placementDescription: String {
        guard let frame = statusItem.button()?.window?.frame else { return "absent" }
        return "origin (\(frame.origin.x), \(frame.origin.y)) size \(frame.width) x \(frame.height)"
    }

    /// Draws the strip if it, or the look of the bar, differs from what the item last drew.
    func show(_ strip: Strip) {
        guard strip != self.strip || currentAppearance != look else { return }
        self.strip = strip
        draw()
    }

    /// Draws the strip that the item holds as the bar looks now. The Mac's notices of another look and of another accessibility
    /// setting come here, and each draws, because the picture depends on two of those settings too: Increase Contrast and
    /// Differentiate Without Colour.
    private func draw() {
        guard let strip else { return }
        let look = currentAppearance
        self.look = look
        guard let button = statusItem.button() else { return }

        button.image = renderer.image(
            for: strip.batteries,
            appearance: look,
            increaseContrast: mac.increasesContrast(),
            differentiateWithoutColor: mac.differentiatesWithoutColour()
        )
        button.imageScaling = .scaleNone
        statusItem.setWidth(StatusStripRenderer.itemLength(cellCount: strip.batteries.count))
        button.toolTip = strip.tooltip
        // The whole strip is one sentence, and it is re-read on every render,
        // because every render is a new set of numbers.
        button.setAccessibilityLabel(strip.spoken)
    }

    func showPanel() {
        guard let button = statusItem.button() else { return }
        if placement.panelHangsFromTheBatteries {
            panel?.show(relativeTo: button)
        } else {
            panel?.showUnanchored(from: button)
        }
    }

    /// The keyboard's click: shows the panel, or puts it away if it is up.
    func togglePanel() {
        guard statusItem.button() != nil else { return }
        if panel?.isPanelShown == true {
            panel?.hide(reason: .statusItemToggle)
            return
        }
        showPanel()
    }

    /// Ends the item's notices and its wait for the window to hold still, and gives its place in the menu bar back. The wake is the
    /// controller's. macOS keeps the place for the next launch unless it is to be forgotten. The controller calls this, once.
    func remove(forgettingPlace: Bool) {
        panel = nil
        onPlacementChange = nil
        appearanceProbe.onAppearanceChange = nil
        appearanceProbe.onWindowChange = nil
        placementSettleWait.map(mac.endWait)
        placementSettleWait = nil
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if forgettingPlace { statusItem.setName(nil) }
        statusItem.giveBack()
    }

    @objc private func statusButtonClicked(_ sender: NSStatusBarButton) {
        let click = StatusItemClick(mac.lastEvent().map { ($0.type, $0.modifierFlags) })
        guard click == .menu else {
            panel?.togglePanel(relativeTo: sender)
            return
        }

        rightClickMenu.delegate = self
        statusItem.setMenu(rightClickMenu)
        statusItem.openMenu()
    }

    public func menuDidClose(_ menu: NSMenu) {
        statusItem.setMenu(nil)
    }

    @objc private func accessibilityDisplayOptionsChanged(_ notification: Notification) {
        draw()
    }

    /// Follows the item's window until macOS has finished deciding where to put it.
    ///
    /// The window arrives unsized — measured here at origin (0, 0), height 0 — and is moved
    /// and sized afterwards, so the first frame answers nothing. These two notifications are
    /// the moments the answer can change, and there is no third.
    private func watchPlacement() {
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didMoveNotification, object: nil)
        center.removeObserver(self, name: NSWindow.didResizeNotification, object: nil)
        if let window = statusItem.button()?.window {
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                center.addObserver(
                    self,
                    selector: #selector(statusItemWindowGeometryChanged(_:)),
                    name: name,
                    object: window
                )
            }
        }
        scheduleSettledPlacementRead()
    }

    @objc private func statusItemWindowGeometryChanged(_ notification: Notification) {
        scheduleSettledPlacementRead()
    }

    private func scheduleSettledPlacementRead() {
        placementSettleWait.map(mac.endWait)
        placementSettleWait = mac.wait(
            Self.placementSettleInterval, Self.placementSettleInterval / 2, self, #selector(placementSettled)
        )
    }

    @objc private func placementSettled() {
        placementSettleWait = nil
        onPlacementChange?()
    }
}
