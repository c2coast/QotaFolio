import AppKit

/// Watches the clicks and keys for as long as the panel is open, and tells the controller which of them is a way out of it. Every
/// click in another app is one, without asking `PanelEvent`. Of what QotaFolio itself gets, `PanelEvent` says which is. What each
/// does is the controller's.
@MainActor final class PanelDismissalMonitor {
    private weak var panel: NSPanel?
    private weak var statusButton: NSStatusBarButton?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var escape: (() -> Void)?
    private var dismiss: ((PanelDismissReason) -> Void)?

    /// How the clicks and keys are watched.
    private let mac: PanelMac

    init(mac: PanelMac) {
        self.mac = mac
    }

    func start(
        panel: NSPanel,
        statusButton: NSStatusBarButton,
        escape: @escaping () -> Void,
        dismiss: @escaping (PanelDismissReason) -> Void
    ) {
        stop()
        self.panel = panel
        self.statusButton = statusButton
        self.escape = escape
        self.dismiss = dismiss

        let mouseEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localMonitor = mac.watchHere([mouseEvents, .keyDown]) { [weak self] event in
            guard let self else { return event }
            return self.handleLocal(event)
        }

        // A menu-bar panel closes as the user goes elsewhere: that is the convention, and it
        // needs a monitor that sees clicks this application never receives.
        globalMonitor = mac.watchElsewhere(mouseEvents) { [weak self] _ in
            Task { @MainActor in
                self?.dismiss?(.outsideApplicationClick)
            }
        }
    }

    func stop() {
        if let localMonitor {
            mac.stopWatching(localMonitor)
            self.localMonitor = nil
        }
        if let globalMonitor {
            mac.stopWatching(globalMonitor)
            self.globalMonitor = nil
        }
        panel = nil
        statusButton = nil
        escape = nil
        dismiss = nil
    }

    /// Whether an event's window is the panel or a window the panel is responsible for.
    ///
    /// **Ancestry, never app ownership.** A local monitor runs synchronously, before the event
    /// reaches its target window, so whatever this answers happens to the event before any control
    /// sees it. Asking `event.window === panel` instead reads every window the panel itself put
    /// on screen as somewhere else.
    ///
    /// The opposite mistake would be to ask whether the window belongs to this application.
    /// Settings is this application's window, and clicking it must still dismiss the panel — the
    /// panel is a menu-bar surface, and a menu-bar surface closes when the user goes elsewhere,
    /// including elsewhere in the same app. Walking `sheetParent` and `parent` up from the event's
    /// window answers the question that actually matters: is this window part of the panel?
    private func isPanelDescendant(_ window: NSWindow?) -> Bool {
        guard let panel else { return false }
        var candidate = window
        while let current = candidate {
            if current === panel { return true }
            candidate = current.sheetParent ?? current.parent
        }
        return false
    }

    /// Where an event is. The button's window is wider than the button, so the point counts and not the window alone.
    private func place(of event: NSEvent) -> PanelEvent.Place {
        if isPanelDescendant(event.window) { return .panel }
        if let statusButton,
           event.window === statusButton.window,
           statusButton.bounds.contains(statusButton.convert(event.locationInWindow, from: nil)) {
            return .batteries
        }
        return .elsewhere
    }

    private func handleLocal(_ event: NSEvent) -> NSEvent? {
        let what: PanelEvent = event.type == .keyDown ? .key(code: event.keyCode) : .click
        let answer = what.answer(in: place(of: event))
        switch answer.tells {
        case .escape: escape?()
        case .clickInAnotherWindow: dismiss?(.outsideLocalClick)
        case nil: break
        }
        return answer.reachesItsWindow ? event : nil
    }
}
