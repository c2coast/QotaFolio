import AppKit

extension AppKitStatusItemSurface {
    func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        let click = StatusItemClick(mac.lastEvent().map { ($0.type, $0.modifierFlags) })
        guard click == .menu, let menu = rightClickMenu else {
            panel?.togglePanel(relativeTo: sender)
            return
        }

        menu.delegate = self
        statusItem.setMenu(menu)
        statusItem.openMenu()
    }

    public func menuDidClose(_ menu: NSMenu) {
        statusItem.setMenu(nil)
    }
}
