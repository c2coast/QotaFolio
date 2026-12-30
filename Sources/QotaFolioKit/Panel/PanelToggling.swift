import AppKit

@MainActor public protocol PanelToggling: AnyObject {
    var isPanelShown: Bool { get }

    /// The flow's other surface, which the Settings window installs.
    ///
    /// nil until it does. A panel with no second surface presents every flow itself.
    var settingsAddFlowSurface: (any SettingsAddFlowPresenting)? { get set }

    func togglePanel(relativeTo button: NSStatusBarButton)
    func show(relativeTo button: NSStatusBarButton)
    /// Shows the panel without hanging it off the button's frame.
    ///
    /// For the one case where that frame is not a place on screen: macOS 26 refuses a status
    /// item behind "Allow in the Menu Bar" by handing the app a proxy window with a nonsense
    /// frame. The button is still passed, because the panel takes its appearance, its
    /// highlight and its dismissal monitor from it — only the position is unavailable.
    func showUnanchored(from button: NSStatusBarButton)
    func hide(reason: PanelDismissReason)
}
