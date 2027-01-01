import AppKit

extension AppKitStatusItemSurface {
    func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        let click = StatusItemClick(NSApp.currentEvent.map { ($0.type, $0.modifierFlags) })
        guard click == .menu, let menu = rightClickMenu else {
            panel?.togglePanel(relativeTo: sender)
            return
        }

        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    public func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
    }
}
