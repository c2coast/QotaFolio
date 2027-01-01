import AppKit

/// What QotaFolio's item in the menu bar, the batteries, does to the Mac and asks of it: each a function that `tools/signin-places`
/// replaces, so that the item's real code runs and nothing comes into the menu bar. `AppKitStatusItemSurface` decides when each is
/// called and in what order, but for the time and the wake, which `StatusItemController` asks for. Nothing here decides anything.
///
/// `live` is the app's, and `ProductionAppRuntime` alone hands it over, on the app's clock. A tool or a test that reached it would
/// put a second set of batteries into the person's menu bar, or open a menu there. `checks/quiet-tools.test.mjs` refuses `live` to
/// a tool, and `checks/hostless.test.mjs` refuses the type to a test. `quiet-tools` also keeps the call for an item and the press
/// that opens a menu out of every other file of the app, and `live` out of every other but the one that hands it over.
@MainActor public struct StatusItemMac {
    /// Asks macOS for a place in the menu bar, and gives the item that stands for it.
    var item: () -> Item
    /// The event that QotaFolio handled last. When the button acts for a click, this is that click. VoiceOver presses it too, and
    /// then it is not.
    var lastEvent: () -> NSEvent?
    /// Whether the person has Increase Contrast on.
    var increasesContrast: () -> Bool
    /// Whether the person has Differentiate Without Colour on.
    var differentiatesWithoutColour: () -> Bool
    /// Waits so many seconds, and as many more as the leeway allows, and then sends the message to the object, once. What it gives
    /// back ends the wait.
    var wait: (_ seconds: TimeInterval, _ leeway: TimeInterval, _ object: Any, _ message: Selector) -> Any
    /// The time, as the app's clock says it.
    var now: () -> Date
    /// Waits until the app's clock says the time, and as many seconds more as the leeway allows, and then does what it is handed, once.
    /// What it gives back ends the wait.
    var wake: (_ at: Date, _ leeway: TimeInterval, _ does: @escaping @MainActor () -> Void) -> Any
    /// Ends a wait of either kind before its time. Nothing comes of it then.
    var endWait: (Any) -> Void

    /// The item that macOS gave, and what QotaFolio does to it.
    @MainActor struct Item {
        /// The batteries' button, which the picture, the hover and the click belong to.
        var button: () -> NSStatusBarButton?
        /// Sets the name under which macOS keeps the item's place between two launches. With none, macOS forgets the place.
        var setName: (String?) -> Void
        var setIsVisible: (Bool) -> Void
        var setWidth: (CGFloat) -> Void
        /// Hangs a menu on the item, which the next press of its button opens, or takes it off.
        var setMenu: (NSMenu?) -> Void
        /// Presses the button, which opens the menu that hangs on the item, on the screen.
        var openMenu: () -> Void
        /// Gives the item's place in the menu bar back.
        var giveBack: () -> Void
    }

    public static func live(on clock: AppClock) -> StatusItemMac {
        StatusItemMac(
            item: {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                return Item(
                    button: { item.button },
                    setName: { item.autosaveName = $0 },
                    setIsVisible: { item.isVisible = $0 },
                    setWidth: { item.length = $0 },
                    setMenu: { item.menu = $0 },
                    openMenu: { item.button?.performClick(nil) },
                    giveBack: { NSStatusBar.system.removeStatusItem(item) })
            },
            lastEvent: { NSApp.currentEvent },
            increasesContrast: { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast },
            differentiatesWithoutColour: { NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor },
            wait: { seconds, leeway, object, message in
                let timer = Timer(timeInterval: seconds, target: object, selector: message, userInfo: nil, repeats: false)
                timer.tolerance = leeway
                RunLoop.main.add(timer, forMode: .common)
                return timer
            },
            now: clock.now,
            wake: { time, leeway, does in
                // A timer goes by the Mac's clock, and the clock of a build on a recording stands elsewhere.
                let timer = Timer(fire: clock.macTime(of: time), interval: 0, repeats: false) { _ in MainActor.assumeIsolated { does() } }
                timer.tolerance = leeway
                RunLoop.main.add(timer, forMode: .common)
                return timer
            },
            endWait: { ($0 as? Timer)?.invalidate() })
    }
}
