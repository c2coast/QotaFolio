import AppKit
import Kit
@testable import QotaFolioKit

// The menu bar's item, the batteries, on the bench of tools/signin-places: the app's own controller of the item and the class that
// draws it, wired to the panel as `ProductionAppRuntime` wires them, on a menu bar that only writes down what it is told. Nothing of
// it asks macOS for a place in the menu bar: the functions of StatusItemMac are the bench's, and its button is in a window of the
// bench's own, which is never ordered onto a screen. checks/quiet-tools.test.mjs refuses a tool the app's functions.
//
// Every wait is on the bench's clock, and a scenario moves it.

/// The item, and what of the Mac it reaches.
@MainActor final class BenchItem {
    private let record: Record
    private let clock: MovedClock
    private let began: ContinuousClock.Instant
    /// The item's button, which macOS gives no window at first.
    let button: ToldButton
    private(set) var window: NSWindow?
    /// The batteries' menu, as the runtime hands one in. The app's own is ProductionStatusMenuController's, which is in the app's
    /// target and which no tool compiles.
    let menu = NSMenu()
    private(set) var controller: StatusItemController!
    private var surface: AppKitStatusItemSurface!

    /// What the Mac says of the last click, and of the two settings.
    var lastEvent: NSEvent?
    var increasesContrast = false
    var differentiatesWithoutColour = false
    private var settling: (id: Int, end: ContinuousClock.Instant, object: NSObject, message: Selector)?
    private var waits = 0
    fileprivate var wake: (at: Date, does: @MainActor () -> Void)?
    private let macsZone = NSTimeZone.default

    init(on bench: Bench) {
        (record, clock, began) = (bench.record, bench.clock, bench.clock.now)
        button = ToldButton(frame: NSRect(x: 0, y: 0, width: 130, height: 30))
        menu.addItem(withTitle: "An item of the bench's", action: nil, keyEquivalent: "")
        // The batteries' hover says a time in the Mac's zone.
        NSTimeZone.default = Afternoon.zone
        // A bar that is light whatever the Mac's own look is.
        button.appearance = NSAppearance(named: .aqua)
        button.record = record
        button.read = { [unowned self, unowned bench] in picture($0, in: bench) }
        surface = AppKitStatusItemSurface(rightClickMenu: menu, mac: mac())
        controller = StatusItemController(catalog: bench.catalog, store: bench.store, visibility: bench.visibility, scheduler: ToldWakes(self, record),
                                          surface: surface, stripShows: bench.stripShows)
        controller.panel = bench.controller
    }

    /// So that nothing of it is heard while the next scenario plays. The button leaves its window while the bench is still there to
    /// hear of it: an item that was not given back, because the code that does it is broken, asks for a wait then.
    func ends() {
        controller.remove()
        button.removeFromSuperview()
        NSTimeZone.default = macsZone
    }

    // MARK: - The Mac, which writes down what it is told

    private func mac() -> StatusItemMac {
        StatusItemMac(
            item: { [unowned self] in
                record.call("mac.item(), which in the app asks macOS for a place in the menu bar")
                return StatusItemMac.Item(
                    button: { [button] in button },
                    setName: { [record] in record.call("item.setName(\($0 ?? "none"))") },
                    setIsVisible: { [record] in record.call("item.setIsVisible(\($0))") },
                    setWidth: { [record] in record.call("item.setWidth(\($0))") },
                    setMenu: { [record] in record.call("item.setMenu(\($0.map { "the menu of \($0.items.map(\.title))" } ?? "none"))") },
                    openMenu: { [record] in record.call("item.openMenu(), which in the app opens the menu on the screen") },
                    windowFrame: { [unowned self] in window?.frame },
                    giveBack: { [record] in record.call("item.giveBack()") })
            },
            lastEvent: { [unowned self] in lastEvent },
            increasesContrast: { [unowned self] in increasesContrast },
            differentiatesWithoutColour: { [unowned self] in differentiatesWithoutColour },
            wait: { [unowned self] seconds, leeway, object, message in
                waits += 1
                record.call("mac.wait(\(seconds) seconds, and as many as \(leeway) more)")
                settling = (waits, clock.now + .seconds(seconds), object as! NSObject, message)
                return waits
            },
            endWait: { [unowned self] wait in
                record.call(settling?.id == wait as? Int ? "mac.endWait()" : "mac.endWait(), of a wait that is over")
                settling = nil
            })
    }

    /// The moment as the app's clock says it, which goes on from the scenario's as the bench's clock is moved.
    var now: Date { Afternoon.now.addingTimeInterval((clock.now - began) / .seconds(1)) }

    /// Does what is due, now that the time has passed: first the wait of the item's window, then the wake of the strip.
    func timePassed() {
        if let (_, end, object, message) = settling, clock.now >= end {
            settling = nil
            record.call("the wait is over")
            _ = object.perform(message)
        }
        if let wake, now >= wake.at {
            self.wake = nil
            record.call("the wake comes")
            wake.does()
        }
    }

    // MARK: - What macOS does to the item

    /// macOS gives the button a window, or another one, and the button comes into it.
    func givesWindow(_ frame: NSRect) -> NSWindow {
        let window = BarWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setFrame(frame, display: false)
        self.window = window
        window.contentView!.addSubview(button)
        return window
    }

    /// Where the item's window is, as the window says it.
    var place: String {
        window.map { "at \(Int($0.frame.minX)), \(Int($0.frame.minY)), \(Int($0.frame.width)) by \(Int($0.frame.height))" } ?? "none"
    }

    // MARK: - What a picture is

    /// Every strip's batteries that the app could have drawn in this scenario, the newest first.
    private var batteries: [[Battery]] = []
    private let renderer = StatusStripRenderer()

    /// What the picture shows, found by drawing what the app holds, or held before, in each look that the bar can have until one is
    /// the same picture, point for point.
    private func picture(_ image: NSImage?, in bench: Bench) -> String {
        guard let image else { return "none" }
        let words = TimeWords(timeZone: Afternoon.zone, now: now)
        for shows in [bench.stripShows.shows, .week, .session] {
            let strip = Strip(of: bench.catalog.loadState, accounts: bench.catalog.accounts,
                              visible: projectedVisibleAccounts(bench.catalog.accounts, using: bench.visibility),
                              readings: bench.store.readings, askings: bench.store.askings, shows: shows, words: words)
            if !batteries.contains(strip.batteries) { batteries.insert(strip.batteries, at: 0) }
        }
        for batteries in batteries {
            for look in [MenuBarAppearance.aqua, .darkAqua] {
                for (contrast, plain) in [(false, false), (true, false), (false, true), (true, true)] {
                    let drawn = renderer.image(for: batteries, appearance: look, increaseContrast: contrast, differentiateWithoutColor: plain)
                    guard drawn.size == image.size, points(of: drawn) == points(of: image) else { continue }
                    let said = batteries.map { $0.fill.map { "\($0.left) left, \($0.level)" } ?? "an outline" }
                    return "\(said.isEmpty ? ["one outline, for no account"] : said) on a \(look == .aqua ? "light" : "dark") bar"
                        + (contrast ? ", with more contrast" : "") + (plain ? ", without colour" : "")
                }
            }
        }
        return "another picture than any that the app held"
    }

    private func points(of image: NSImage) -> Data? {
        image.cgImage(forProposedRect: nil, context: nil, hints: nil)?.dataProvider?.data as Data?
    }
}

/// The batteries' button, which writes down what it is given to show and to say.
@MainActor final class ToldButton: NSStatusBarButton {
    var record: Record?
    var read: (NSImage?) -> String = { _ in "" }

    override var image: NSImage? { didSet { record?.call("batteries.image = \(read(image))") } }
    override var toolTip: String? { didSet { record?.call("batteries.toolTip = \(toolTip?.replacing("\n", with: " / ") ?? "none")") } }
    override func setAccessibilityLabel(_ label: String?) {
        super.setAccessibilityLabel(label)
        record?.call("batteries.setAccessibilityLabel(\(label ?? "none"))")
    }
}

/// The window that macOS gives the item, which stands where macOS says and is as small as it says.
private final class BarWindow: NSWindow {
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

/// The wakes of the strip, on the bench's clock. The item's controller asks for the time once at each making of its strip, and for
/// nothing else, so the line of it says that the strip is made, whether or not what comes of it is drawn.
@MainActor private final class ToldWakes: CandidacyScheduling {
    private unowned let item: BenchItem
    private let record: Record
    init(_ item: BenchItem, _ record: Record) { (self.item, self.record) = (item, record) }

    var now: Date {
        record.call("the strip is made, at \(Self.says(item.now))")
        return item.now
    }

    func schedule(at deadline: Date, tolerance: TimeInterval, _ action: @escaping @MainActor () -> Void) -> any CandidacyWake {
        record.call("a wake is set for \(Self.says(deadline)), and as many as \(tolerance) seconds more")
        item.wake = (deadline, action)
        return Wake(item, record)
    }

    private final class Wake: CandidacyWake {
        private unowned let item: BenchItem
        private let record: Record
        init(_ item: BenchItem, _ record: Record) { (self.item, self.record) = (item, record) }
        func cancel() {
            record.call("the wake is taken back")
            item.wake = nil
        }
    }

    private static func says(_ moment: Date) -> String {
        moment.formatted(Date.VerbatimFormatStyle(
            format: "\(weekday: .abbreviated) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            locale: Locale(identifier: "en_GB"), timeZone: Afternoon.zone, calendar: Calendar(identifier: .gregorian)))
    }
}
