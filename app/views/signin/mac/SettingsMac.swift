import AppKit
import SwiftUI

/// What Settings does to the Mac when it opens or a sign-in brings it forward: each a function that a bench replaces, so
/// that the real presenter runs with no window on screen. `SettingsWindowPresenter` decides when each is called and in what
/// order.
///
/// `live` is the app's, and `ProductionAppRuntime` hands it over. Each of its functions is the line that stood in the
/// presenter, moved here as it was.
@MainActor public struct SettingsMac {
    /// Makes QotaFolio the active app.
    var activate: () -> Void
    /// Shows Settings' window.
    var show: (NSWindowController?) -> Void
    /// Puts Settings' window in front, and gives it the keyboard.
    var bringForward: (NSWindow?) -> Void
    /// What is told that the sign-in's sheet comes or goes, in place of the sheet itself. None in the app, where SwiftUI
    /// attaches the sheet to the window. See `SignInSheet`.
    var sheet: Instead<Binding<Bool>>?

    public static var live: SettingsMac {
        SettingsMac(
            activate: { NSApp.activate() },
            show: { $0?.showWindow(nil) },
            bringForward: { $0?.makeKeyAndOrderFront(nil) },
            sheet: nil)
    }
}
