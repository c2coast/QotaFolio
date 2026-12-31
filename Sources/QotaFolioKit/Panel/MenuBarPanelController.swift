import AppKit
import Observation
import SwiftUI

/// Forwards the panel's AppKit window callbacks to its controller.
///
/// `MenuBarPanelController` is generic, and a generic Swift class cannot expose `@objc` members, so
/// the window delegate has to be this small non-generic object. It owns no resource: the controller
/// holds it, `NSWindow.delegate` is weak, and the callback captures the controller weakly.
@MainActor final class PanelWindowObserver: NSObject, NSWindowDelegate {
    var onPanelWindowChanged: (() -> Void)?

    func windowDidResignKey(_ notification: Notification) {
        onPanelWindowChanged?()
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        onPanelWindowChanged?()
    }
}

/// Watches the add flow's phase on the controller's behalf.
///
/// `MenuBarPanelController` is generic, and `withObservationTracking`'s change handler is
/// `@Sendable`, so a capture of the controller drags `Content.Type` across an isolation boundary
/// and does not compile. This small non-generic object does the watching and hands the edge back —
/// the same shape as `PanelWindowObserver` above, for the same kind of reason. Re-arming after
/// every change is how `StatusItemController` observes the catalog: a registration fires once.
@MainActor final class PanelFlowObserver {
    private let addFlow: any AddFlowPresenting
    var onFlowPhaseChanged: (() -> Void)?

    init(addFlow: any AddFlowPresenting) {
        self.addFlow = addFlow
    }

    func arm() {
        withObservationTracking {
            _ = addFlow.activeFlow
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.onFlowPhaseChanged?()
                self.arm()
            }
        }
    }
}

@MainActor public final class MenuBarPanelController<Content: View>: PanelToggling {
    private let catalog: any AccountCataloging
    private let store: any AccountsStoring
    private let addFlow: any AddFlowPresenting
    private let cardDensity: CardDensityChoice
    private let onPanelShown: @MainActor () -> Void
    private let openSettingsAction: OpenSettings
    private let quitAction: QuitApp
    private let contentFactory: @MainActor (
        any AccountCataloging,
        any AccountsStoring,
        any AddFlowPresenting
    ) -> Content

    /// What the panel does to the Mac. This class calls it in its order, and the rules in `app/views/signin/place/` decide
    /// what a sign-in moves.
    private let mac: PanelMac
    private let panel = MenuBarPanel()
    private let monitor: PanelDismissalMonitor
    private let panelObserver = PanelWindowObserver()
    private weak var anchorButton: NSStatusBarButton?

    /// The flow's other surface. Weak: the composition root owns both objects, and the Settings
    /// presenter already holds this controller weakly from its side.
    public weak var settingsAddFlowSurface: (any SettingsAddFlowPresenting)?

    /// The status button the panel was last shown from, kept after the panel leaves the screen.
    ///
    /// `anchorButton` is the button of the visit in progress and is released with the rest of the
    /// panel's residue. This one is how the controller finds its way back on screen when a browser
    /// hands an authorization back to a panel the user had closed in the meantime.
    private weak var lastAnchorButton: NSStatusBarButton?

    /// Where the panel's appearance comes from, asked afresh every time the panel is shown.
    ///
    /// The default is the Mac's own, which is what Control Center's panels wear — not the menu
    /// bar's ink polarity, which follows the wallpaper and can be dark over a light desktop. The
    /// composition root points this at the person's choice in Settings; the photographer sets that
    /// choice to whichever form is being photographed, without changing the Mac's appearance.
    ///
    /// A closure and not a value, because the choice can be made while the panel is away: opening
    /// Settings is a click outside the panel, which puts the panel away, so a panel on screen and
    /// a picker being turned cannot happen at once. Reading it at every showing is therefore the
    /// whole of "live" — and `System` is live in the truest sense, because it leaves the window's
    /// appearance nil and macOS moves it at sunset without anybody being told.
    public var appearanceSource: @MainActor () -> NSAppearance? = { nil }

    /// Whether the panel becomes the key window when it shows. On, as the product wants: a panel the
    /// person opened takes their typing — arrows walk the cards, Return opens one, Escape closes. Off,
    /// a panel a script opened never takes the keystrokes of someone at this Mac. It would otherwise,
    /// even with the app inactive, because it is a non-activating panel.
    public var takesKeyboardFocus = true

    /// How high the slab may be at this showing. Placing the window sets it, and the panel's content keeps to it.
    private let ceiling = SlabCeiling()
    /// Whether macOS put the batteries on the menu bar, as the panel's content reads it too. When it did not, the content has a
    /// row that says so, and the window is made with room for the row.
    private let menuBarPlacement: () -> MenuBarPlacement

    /// The question the panel is asking, for as long as the panel is on screen. See
    /// `AccountPromptState`.
    let accountPrompt = AccountPromptState()

    /// The failed step that the person has heard in the panel. The batteries clear no failed step but that one.
    private let heardStep = HeardStep()

    /// What moves when the step of the sign-in changes. It keeps the step this controller last saw.
    private var moves: SignInMoves
    private let flowObserver: PanelFlowObserver

    public init(
        catalog: any AccountCataloging,
        store: any AccountsStoring,
        addFlow: any AddFlowPresenting,
        cardDensity: CardDensityChoice,
        mac: PanelMac,
        menuBarPlacement: @escaping () -> MenuBarPlacement,
        onPanelShown: @escaping @MainActor () -> Void,
        openSettings: @escaping OpenSettings,
        quit: @escaping QuitApp,
        @ViewBuilder content: @escaping @MainActor (
            any AccountCataloging,
            any AccountsStoring,
            any AddFlowPresenting
        ) -> Content
    ) {
        self.catalog = catalog
        self.store = store
        self.addFlow = addFlow
        self.cardDensity = cardDensity
        self.mac = mac
        self.menuBarPlacement = menuBarPlacement
        self.monitor = PanelDismissalMonitor(mac: mac)
        self.onPanelShown = onPanelShown
        self.openSettingsAction = openSettings
        self.quitAction = quit
        self.contentFactory = content
        self.moves = SignInMoves(from: addFlow.activeFlow)
        self.flowObserver = PanelFlowObserver(addFlow: addFlow)
        // `NSWindow.delegate` is a weak reference and the observer is owned here, so this
        // observation owns no resource and needs no teardown. It is how the controller learns that
        // AppKit removed the panel by itself.
        panelObserver.onPanelWindowChanged = { [weak self] in
            self?.disarmDismissalMonitorIfPanelLeftScreen()
        }
        panel.delegate = panelObserver

        flowObserver.onFlowPhaseChanged = { [weak self] in
            self?.flowPhaseDidChange()
        }
        flowObserver.arm()
    }

    public var isPanelShown: Bool {
        mac.isShown(panel)
    }

    /// Who has the sign-in right now.
    private var signInPlace: SignInPlace? { .having(addFlow, beside: settingsAddFlowSurface) }

    /// Whether the process-wide event monitors are installed right now.
    ///
    /// This is deliberately not the same question as `isPanelShown`. A `.transient` panel is taken
    /// off screen by the system — Mission Control, Expose, a space change — without any call into
    /// this controller, and conflating the two would let the monitors outlive the panel.
    private(set) var dismissalMonitorIsArmed = false

    public func togglePanel(relativeTo button: NSStatusBarButton) {
        if isPanelShown {
            hide(reason: .statusItemToggle)
        } else {
            show(relativeTo: button)
        }
    }

    public func show(relativeTo button: NSStatusBarButton) {
        heOpens(from: button, anchoredToTheButton: true)
    }

    public func showUnanchored(from button: NSStatusBarButton) {
        heOpens(from: button, anchoredToTheButton: false)
    }

    /// The person opens the panel: by the batteries, by the shortcut, or by opening QotaFolio again while it runs. When the
    /// browser hands back, the panel opens without him, and `flowPhaseDidChange` calls `present` itself.
    private func heOpens(from button: NSStatusBarButton, anchoredToTheButton: Bool) {
        guard !isPanelShown else { return }
        switch SignInMoves.whenHeOpensThePanel(at: addFlow.activeFlow, in: signInPlace, heardOnSettings: settingsAddFlowSurface?.heardStep.step) {
        case .toSettings: handOverToSettings()
        case .nothing, .toPanel: present(from: button, anchoredToTheButton: anchoredToTheButton)
        }
    }

    /// The panel gives way, and Settings comes forward with the sign-in.
    private func handOverToSettings() {
        hide(reason: .supersededBySettings)
        settingsAddFlowSurface?.bringAddFlowSurfaceForward()
    }

    private func present(from button: NSStatusBarButton, anchoredToTheButton: Bool) {
        guard !isPanelShown else { return }

        anchorButton = button
        lastAnchorButton = button
        panel.appearance = appearanceSource()
        panel.animationBehavior = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .none
            : .utilityWindow
        store.setPanelVisible(true)
        onPanelShown()

        if panel.contentViewController == nil {
            // Nothing here masks the content. A mask on this layer changes no pixel of the
            // glass's own shadow, and it costs the material the bleed its own edge needs. The cut
            // of the panel's contents to the slab's outline is done in `PanelRoot`, where the
            // outline is.
            panel.contentViewController = makeHostingController()
        }

        mac.place(panel, anchoredToTheButton ? button : nil, ceiling, menuBarPlacement().showsRowInPanel)
        armDismissalMonitor(statusButton: button)
        mac.light(button, true)
        orderFront()
    }

    /// Puts the panel in front. On screen already, this is what moves it onto the space a browser is full-screen on.
    private func orderFront() {
        if takesKeyboardFocus {
            mac.showWithKeyboard(panel)
        } else {
            mac.showWithoutKeyboard(panel)
        }
    }

    /// The panel's SwiftUI host, built on the panel's first showing. The panel keeps it from then
    /// on: `contentViewController` is set once, in `present`, and nothing clears it.
    ///
    /// A method and not a `lazy var`, because of where `Content`'s conformance to `View` is used.
    /// `Content` is generic, so that conformance may be isolated to an actor, and Swift 6.4 lets
    /// such a conformance pass only into code isolated the same way (`IsolatedConformances`).
    /// `PanelRoot`'s initializer is main-actor code. A stored property's initial value is not
    /// checked as main-actor code, even in this main-actor class; a method of this class is.
    private func makeHostingController() -> NSHostingController<PanelRoot<Content>> {
        let root = PanelRoot(
            catalog: catalog,
            store: store,
            addFlow: addFlow,
            accountPrompt: accountPrompt,
            heardStep: heardStep,
            cardDensity: cardDensity,
            ceiling: ceiling,
            openSettings: openSettingsAction,
            quit: quitAction,
            pointer: mac.pointer,
            settingsAddFlowSurface: { [weak self] in
                self?.settingsAddFlowSurface
            },
            content: contentFactory
        )
        return NSHostingController(rootView: root)
    }

    public func hide(reason: PanelDismissReason) {
        // Asked before the panel goes, because it is about what the panel shows as he leaves it.
        let leaving = PanelLeaving.by(reason, place: signInPlace, step: addFlow.activeFlow, heard: heardStep.step,
                                      panelIsShown: isPanelShown)
        guard case .goes(let putAway, let clearsFailure) = leaving else { return }

        // The monitors belong to this controller and not to the panel, so they are released whether or not the panel is
        // still on screen.
        releasePanelResidue()
        if putAway { mac.putAway(panel) }
        if clearsFailure { addFlow.acknowledgeFailure() }
    }

    /// Escape, pressed in the panel.
    private func escape() {
        switch PanelEscape.pressed(place: signInPlace, step: addFlow.activeFlow, asksQuestion: accountPrompt.prompt != nil) {
        case .clearsFailure: addFlow.acknowledgeFailure()
        case .cancelsSignIn: addFlow.cancelActiveFlow()
        case .dropsQuestion: accountPrompt.clear()
        case .closesPanel: hide(reason: .escape)
        }
    }

    /// The step of the sign-in is another one, seen after the turn in which it changed.
    private func flowPhaseDidChange() {
        let panelNow = PanelNow(isShown: isPanelShown, canOpen: lastAnchorButton != nil, takesKeyboard: takesKeyboardFocus)
        switch moves.see(addFlow.activeFlow, in: signInPlace, panel: panelNow) {
        case .nothing:
            break
        case .toSettings:
            handOverToSettings()
        case .toPanel(let opens, let activates):
            if opens, let lastAnchorButton { present(from: lastAnchorButton, anchoredToTheButton: true) }
            guard isPanelShown else { return }
            if activates { mac.activate() }
            orderFront()
        }
    }

    private func armDismissalMonitor(statusButton: NSStatusBarButton) {
        monitor.start(panel: panel, statusButton: statusButton, escape: { [weak self] in
            self?.escape()
        }, dismiss: { [weak self] reason in
            self?.hide(reason: reason)
        })
        dismissalMonitorIsArmed = true
    }

    private func disarmDismissalMonitor() {
        monitor.stop()
        dismissalMonitorIsArmed = false
    }

    /// Lets go of the panel if macOS has taken it off the screen.
    ///
    /// AppKit calls this controller's window-delegate methods when the panel resigns key or changes
    /// occlusion state, which is what happens when the system removes a `.transient` window. The
    /// check runs on the next main-actor turn because the panel's visibility is settled by then.
    private func disarmDismissalMonitorIfPanelLeftScreen() {
        guard dismissalMonitorIsArmed else { return }
        Task { @MainActor [weak self] in
            guard let self, self.dismissalMonitorIsArmed, !self.isPanelShown else { return }
            self.hide(reason: .takenByMacOS)
        }
    }

    /// Releases everything the controller holds on the panel's behalf once the panel is off screen.
    private func releasePanelResidue() {
        disarmDismissalMonitor()
        // The prompt lasts exactly as long as the user's ability to answer it. The hosting
        // controller is built once and never torn down, so a prompt left here would be waiting on
        // the next visit — a destructive question nobody asked, about whichever account still
        // matched.
        accountPrompt.clear()
        store.setPanelVisible(false)
        mac.light(anchorButton, false)
        mac.focus(anchorButton)
        anchorButton = nil
    }
}
