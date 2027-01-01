import AppKit

/// What the panel does to the Mac when it shows, goes, comes back with a sign-in or watches for the way out, and what
/// it asks of the pointer: each a function that `tools/signin-places` replaces, so that the real controller runs with no panel
/// on screen.
/// `MenuBarPanelController` and `PanelDismissalMonitor` decide when each is called and in what order, but for `pointer`:
/// the controller hands that one to the panel's list, which calls it. Nothing here decides anything about a sign-in.
///
/// `live` is the app's, and `ProductionAppRuntime` hands it over.
@MainActor public struct PanelMac {
    /// Whether the panel is on screen.
    var isShown: (MenuBarPanel) -> Bool
    /// Puts the panel's window under the status button, or under the middle of the menu bar when there is no button, and tells
    /// the panel's content how high the slab may be there. The last value is whether the panel shows the row about hidden batteries.
    var place: (MenuBarPanel, NSStatusBarButton?, SlabCeiling, Bool) -> Void
    /// Lights the batteries for as long as the panel is open.
    var light: (NSStatusBarButton?, Bool) -> Void
    /// Hands the keyboard back to the batteries as the panel goes.
    var focus: (NSStatusBarButton?) -> Void
    /// Puts the panel in front, and gives it the keyboard.
    var showWithKeyboard: (MenuBarPanel) -> Void
    /// Puts the panel in front, and leaves the keyboard where it is.
    var showWithoutKeyboard: (MenuBarPanel) -> Void
    /// Takes the panel off the screen.
    var putAway: (MenuBarPanel) -> Void
    /// Makes QotaFolio the active app.
    var activate: () -> Void
    /// Watches the clicks and keys that QotaFolio gets, before the window they are for does. What the handler gives back is
    /// what that window gets.
    var watchHere: (NSEvent.EventTypeMask, @escaping (NSEvent) -> NSEvent?) -> Any?
    /// Watches the clicks that other apps get.
    var watchElsewhere: (NSEvent.EventTypeMask, @escaping (NSEvent) -> Void) -> Any?
    /// Ends either watch.
    var stopWatching: (Any) -> Void
    /// Where the pointer is on the screen, in points, with the origin at the bottom left of the primary screen. The panel's list asks it.
    var pointer: @MainActor () -> CGPoint

    public static var live: PanelMac {
        PanelMac(
            isShown: { $0.isVisible },
            place: layoutPanel,
            light: { $0?.highlight($1) },
            focus: { button in button?.window?.makeFirstResponder(button) },
            showWithKeyboard: { $0.makeKeyAndOrderFront(nil) },
            showWithoutKeyboard: { $0.orderFrontRegardless() },
            putAway: { $0.orderOut(nil) },
            activate: { NSApplication.shared.activate() },
            watchHere: { NSEvent.addLocalMonitorForEvents(matching: $0, handler: $1) },
            watchElsewhere: { NSEvent.addGlobalMonitorForEvents(matching: $0, handler: $1) },
            stopWatching: { NSEvent.removeMonitor($0) },
            pointer: { NSEvent.mouseLocation })
    }
}

/// Puts the window where the panel goes, at the full height the panel is allowed there.
///
/// The window is the stage, not the actor. It is clear, so its size is not something anybody
/// can see; what a person sees is the glass, top-pinned inside it, and the glass is SwiftUI's
/// to move. Sizing the window to the content instead — following it up and down as cards open
/// and close — puts a second clock on the same motion: `setFrame` re-lays out the hosting view
/// there and then, outside the animation, so an opening panel jumps a quarter of its travel in
/// one frame and glides the rest, while a closing one glides the whole way. Same curve, two
/// different motions. So the window is set once, when
/// the panel is shown, and stands still while the glass does the moving.
///
/// `PanelStand` says where that is and how high. The content hears of the same height, through `ceiling`, before the window is set.
@MainActor private func layoutPanel(_ panel: MenuBarPanel, relativeTo button: NSStatusBarButton?, under ceiling: SlabCeiling, rowShows: Bool) {
    let screen = button?.window?.screen ?? NSScreen.main ?? NSScreen.screens[0]
    let buttonRect = button.flatMap { button in
        button.window.map { $0.convertToScreen(button.convert(button.bounds, to: nil)) }
    }
    let stand = PanelStand(under: buttonRect, on: screen.visibleFrame, rowShows: rowShows)
    ceiling.take(stand.slabHeight)
    if stand.window != panel.frame {
        panel.setFrame(stand.window, display: true)
    }
}
