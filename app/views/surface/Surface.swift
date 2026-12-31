import SwiftUI

// What a surface of the app, the panel or Settings' window, hands the views in it: the clock its times are said by, the
// browser its pages open in and whether it is on screen, which is yes where nothing says otherwise. The panel also hands
// where the pointer is, and how to open Settings and to quit.

public typealias OpenSettings = @MainActor () -> Void
/// Quits QotaFolio. The app hands in its own, `requestApplicationTermination`, because the framework quits nothing.
public typealias QuitApp = @MainActor () -> Void

// The three keys of a function are written out, because the compiler refuses `@Entry` for one: two functions cannot be
// compared.
private struct PointerOnScreenKey: EnvironmentKey {
    static let defaultValue: @MainActor () -> CGPoint = { .zero }
}

private struct OpenQotaFolioSettingsKey: EnvironmentKey {
    static let defaultValue: OpenSettings = {}
}

private struct QuitQotaFolioKey: EnvironmentKey {
    static let defaultValue: QuitApp = {}
}

extension EnvironmentValues {
    /// The app's one clock. Every time of day a window shows is worked out from it. The runtime sets it on the panel and on
    /// the Settings window.
    @Entry public var appClock: AppClock = .mac

    /// Whether the surface that draws this view is on screen. A view that draws itself again each second or minute asks it
    /// first, because SwiftUI does not stop a `TimelineView` when its window leaves the screen: measured, at full rate, for
    /// an `NSPanel` that was ordered out and for a sheet whose window was.
    ///
    /// It is not "is the panel open". A sign-in shows in the panel or in the sheet on Settings, and a countdown that asked
    /// about the panel would stand still in the sheet.
    ///
    /// A view that is drawn is seen, so the answer is yes unless the surface says otherwise. `PanelRoot` is the one that has
    /// to, because the panel's content outlives its window.
    @Entry var surfaceIsOnScreen = true

    /// Where the pointer is on the screen, for a view that is told that the pointer came and has to know whether it moved: a view
    /// of the app names no event. Only the panel hands it in, through `PanelRoot`, because its list alone asks (`KeyboardRing`).
    /// Anywhere else it says the same place always.
    var pointerOnScreen: @MainActor () -> CGPoint {
        get { self[PointerOnScreenKey.self] }
        set { self[PointerOnScreenKey.self] = newValue }
    }
}

public extension EnvironmentValues {
    var openQotaFolioSettings: OpenSettings {
        get { self[OpenQotaFolioSettingsKey.self] }
        set { self[OpenQotaFolioSettingsKey.self] = newValue }
    }

    var quitQotaFolio: QuitApp {
        get { self[QuitQotaFolioKey.self] }
        set { self[QuitQotaFolioKey.self] = newValue }
    }
}

extension View {
    /// Every page and pane a view opens, through `openURL` or a `Link`, goes to the app's browser
    /// edge: the Mac's browser in the app, the stage's printer on a lane. The runtime sets it on the
    /// panel and on the Settings window.
    public func opening(through browser: any BrowserOpening) -> some View {
        environment(\.openURL, OpenURLAction { url in
            Task { _ = await browser.open(url) }
            return .handled
        })
    }
}
