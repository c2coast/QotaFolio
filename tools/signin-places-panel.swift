import AppKit
import Kit
@testable import QotaFolioKit

// What a person does in the open panel other than signing in and acting on an account, on the bench of tools/signin-places: he
// opens a card, presses Retry, chooses from the footer's menu, waits for a Refresh and its numbers, and meets the screen of a
// list that cannot be read and the row about hidden batteries. And what the panel's window is, and which click and key is a way
// out of it. Each scenario's name begins with open-panel-.

extension Bench {
    /// Writes down what VoiceOver finds in the panel, the whole of it.
    fileprivate func writePanel() throws {
        writesAll = true
        try writeElements(of: .panel)
    }

    fileprivate func writeFootersMenu() throws {
        writesAll = true
        record.stands("the footer's menu")
        write(try footersMenu())
    }

    /// Presses a card, which opens or closes it, and waits until its motion is over, which takes three tenths of a second and
    /// the end of a spring on the Mac's own clock. While it runs, SwiftUI draws the footer again at each step. A footer that was
    /// made anew meanwhile then had the name of its menu in one run and "More" alone in the next.
    fileprivate func pressesCard(_ name: String) async throws {
        try await presses("the card of \(name)", AXIdentifiers.accountSummary(try account(name)), in: .panel)
        try await Task.sleep(for: .milliseconds(700))
        try writePanel()
    }

    fileprivate func pressesRetry(_ name: String) async throws {
        try await presses("Retry on the card of \(name)", AXIdentifiers.accountRetry(try account(name)), in: .panel)
    }

    fileprivate func pressesOpenSettings(_ name: String) async throws {
        try await presses("Open Settings… on the card of \(name)", AXIdentifiers.accountOpenSettings(try account(name)), in: .panel)
    }

    /// The footer's menu, filled and not opened. It is the one with Settings… in it.
    private func footersMenu() throws -> NSMenu {
        guard let menu = try menus(in: .panel).first(where: { $0.items.contains { $0.title == "Settings…" } }) else { throw NotDone("the footer has no menu") }
        return menu
    }

    fileprivate func choosesInTheFooter(_ title: String) async throws {
        try await happens("He chooses \(title) in the footer's menu.") {
            let menu = try footersMenu()
            guard let item = menu.items.firstIndex(where: { $0.title == title }) else { throw NotDone("the footer's menu has no \(title)") }
            guard menu.items[item].isEnabled else { return record.stands("it is dimmed") }
            menu.performActionForItem(at: item)
        }
    }

    /// The Refresh ends, and then its numbers come, which is the app's order. An account that it asked in vain is there with why.
    fileprivate func refreshEnds(with brought: KeyValuePairs<String, Usage>) async throws {
        func list(_ names: [String]) -> String { names.formatted(.list(type: .and)) }
        let read = brought.filter { $0.value.failed == nil }.map(\.key)
        try await happens("The Refresh ends, and has read \(list(read)).") { store.refreshEnds(read: try Set(read.map(account))) }
        try await happens("The store hands out what the Refresh brought of \(list(brought.map(\.key))).") {
            for (name, newest) in brought { store.hands(out: newest, of: try account(name)) }
        }
    }

    fileprivate func refreshIsForgotten() async throws {
        try await happens("Five seconds pass, and the store forgets the Refresh.") { store.forgetsRefresh() }
    }

    func batteriesAre(_ placement: MenuBarPlacement, _ words: String) async throws {
        try await happens(words) { batteriesAre.now = placement }
    }

    // MARK: - The panel's window

    fileprivate func looks(_ look: QotaFolioAppearance) async throws {
        try await happens("The choice of light or dark, which Settings offers, is set to \(look.rawValue).") { appearance.appearance = look }
    }

    /// The panel's window as the controller made it and set it at this showing, read from the window.
    fileprivate func writeWindow() {
        guard let panel else { return record.stands("the panel has no window") }
        let spaces: [(NSWindow.CollectionBehavior, String)] = [
            (.canJoinAllSpaces, "canJoinAllSpaces"), (.moveToActiveSpace, "moveToActiveSpace"), (.managed, "managed"), (.transient, "transient"),
            (.stationary, "stationary"), (.participatesInCycle, "participatesInCycle"), (.ignoresCycle, "ignoresCycle"),
            (.fullScreenPrimary, "fullScreenPrimary"), (.fullScreenAuxiliary, "fullScreenAuxiliary"), (.fullScreenNone, "fullScreenNone"),
        ]
        let fades: [NSWindow.AnimationBehavior: String] = [.default: "default", .none: "none", .documentWindow: "documentWindow",
                                                           .utilityWindow: "utilityWindow", .alertPanel: "alertPanel"]
        record.stands("the window's level: \(panel.level == .popUpMenu ? "popUpMenu" : "\(panel.level.rawValue)")")
        record.stands("its behaviour across spaces: \(spaces.filter { panel.collectionBehavior.contains($0.0) }.map(\.1))")
        record.stands("it hides when QotaFolio stops being the active app: \(panel.hidesOnDeactivate)")
        record.stands("it can take the keyboard: \(panel.canBecomeKey), without making QotaFolio the active app: \(panel.styleMask.contains(.nonactivatingPanel))")
        record.stands("it can be the main window: \(panel.canBecomeMain)")
        record.stands("it has a title bar: \(panel.styleMask.contains(.titled)), and can be dragged: \(panel.isMovable)")
        record.stands("it has a shadow of its own: \(panel.hasShadow), and is opaque: \(panel.isOpaque), on the colour \(panel.backgroundColor == .clear ? "clear" : "\(panel.backgroundColor!)")")
        record.stands("its content fills the whole of it: \(panel.styleMask.contains(.fullSizeContentView))")
        // Once its content is in it, a window says that it does, whatever it was made to do. So one with no content is asked too.
        record.stands("it works out the way of the Tab key again as its content changes: \(panel.autorecalculatesKeyViewLoop), and as it is made: \(MenuBarPanel().autorecalculatesKeyViewLoop)")
        record.stands("it goes when it closes: \(panel.isReleasedWhenClosed)")
        record.stands("its light or dark: \(panel.appearance?.name.rawValue ?? "the Mac's own")")
        record.stands("its fade: \(fades[panel.animationBehavior] ?? "\(panel.animationBehavior.rawValue)")")
    }

    // MARK: - What a click or a key is to the open panel

    /// A window of QotaFolio's that is neither Settings nor the batteries', and hangs from another window or from none.
    fileprivate func window(hangingFrom parent: NSWindow? = nil, asSheet: Bool = false) -> NSWindow {
        HangingWindow(from: parent, asSheet: asSheet)
    }

    /// Hands an event to the panel's monitor, which has it before the window it is for does.
    fileprivate func sends(_ event: NSEvent, _ words: String) async throws {
        try await happens(words) {
            guard let here else { throw NotDone("no monitor watches") }
            record.stands(here.handler(event) == nil ? "the panel's monitor took it" : "the window it is for gets it")
        }
        if !panelIsShown { try await pressesBatteries() }
    }

    fileprivate func key(_ letter: String, _ code: UInt16, in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                         characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code)!
    }
}

/// A window that says which window it hangs from. AppKit's own calls for a child window and a sheet put it on the screen with
/// its parent, and no window of the bench may be there.
private final class HangingWindow: NSWindow {
    private let from: NSWindow?
    private let asSheet: Bool

    init(from: NSWindow?, asSheet: Bool) {
        (self.from, self.asSheet) = (from, asSheet)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 90, height: 90), styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
    }

    override var parent: NSWindow? { get { asSheet ? nil : from } set {} }
    override var sheetParent: NSWindow? { asSheet ? from : nil }
}

/// Reduce Motion, as this process alone hears it, for as long as a scenario needs it to stand still. The panel's controller
/// asks macOS itself at each showing, and no function stands between them.
@MainActor private enum HeldMotion {
    private static let asked = class_getInstanceMethod(NSWorkspace.self, #selector(getter: NSWorkspace.accessibilityDisplayShouldReduceMotion))!

    static func hold(_ reduced: Bool) -> IMP {
        let answer: @convention(block) (AnyObject) -> Bool = { _ in reduced }
        return method_setImplementation(asked, imp_implementationWithBlock(answer))
    }

    static func giveBack(_ macs: IMP) { method_setImplementation(asked, macs) }
}

private let away = " The panel is away, and Settings was never opened."
private let five = "It is Thursday, five past two in London. Work was read at 13:50, and its sign-in works. Home, which is hidden, was read at 14:05. "
    + "Spare was never read, and at 14:05 its provider could not be reached. Last was read at 13:13, and at 14:05 its setup was broken. Lab waits for its first reading." + away
@MainActor private func numbers(_ scratch: URL) async throws -> Bench {
    try await Bench(accounts: ["Work", "Home", "Spare", "Last", "Lab"], hidden: ["Home"], usage: [
        "Work": Usage(week: 47, session: 38, plan: "Max 20x", lastRead: 15 * 60),
        "Home": Usage(week: 12, lastRead: 0),
        "Spare": Usage(failed: .unavailable),
        "Last": Usage(week: 62, lastRead: 52 * 60, failed: .misconfigured),
        "Lab": Usage(),
    ], in: scratch)
}

/// What a person does in the open panel other than signing in and acting on an account.
@MainActor let inThePanel: [Scene] = [
    Scene(name: "open-panel-a-card-opened-another-in-its-place-and-closed", start: five, app: numbers) {
        try await $0.pressesBatteries()
        try $0.writePanel()
        try await $0.pressesCard("Work")
        try await $0.pressesCard("Last")
        try await $0.pressesCard("Last")
        // An account that was never read opens to nothing more.
        try await $0.pressesCard("Lab")
    },
    Scene(name: "open-panel-a-line-opened-and-closed", start: "Compact Cards is on, so a card is one line. " + five, app: numbers, before: { $0.density.density = .compact }) {
        try await $0.pressesBatteries()
        try $0.writePanel()
        try await $0.pressesCard("Work")
        try await $0.pressesCard("Lab")
        try await $0.pressesCard("Lab")
    },
    Scene(name: "open-panel-a-card-left-open-as-he-leaves-whose-account-is-asked-about-and-then-hidden", start: five, app: numbers) { bench in
        try await bench.pressesBatteries()
        try await bench.pressesCard("Work")
        try await bench.pressesBatteries()
        try await bench.pressesBatteries()
        try bench.writePanel()
        try await bench.asks(.remove(try bench.account("Work")), "Remove Account")
        try await bench.presses("Cancel", AXIdentifiers.removeCancel, in: .panel)
        try bench.writePanel()
        try await bench.pressesCard("Work")
        try await bench.happens("The account Work is hidden.") { bench.visibility.setVisible(false, for: try bench.account("Work")) }
        try await bench.happens("The account Work is shown again.") { bench.visibility.setVisible(true, for: try bench.account("Work")) }
        try bench.writePanel()
    },
    Scene(name: "open-panel-retry-and-open-settings-pressed-on-a-card", start: five, app: numbers) {
        try await $0.pressesBatteries()
        try await $0.pressesRetry("Spare")
        try $0.writePanel()
        try await $0.pressesOpenSettings("Last")
    },
    Scene(name: "open-panel-retry-and-open-settings-pressed-on-a-line", start: "Compact Cards is on, so a card is one line. " + five, app: numbers,
          before: { $0.density.density = .compact }) {
        try await $0.pressesBatteries()
        try await $0.pressesRetry("Spare")
        try $0.writePanel()
        try await $0.pressesOpenSettings("Last")
    },
    Scene(name: "open-panel-compact-cards-pressed-and-chosen-and-settings-chosen", start: five, app: numbers) {
        try await $0.pressesBatteries()
        try $0.writePanel()
        try $0.writeFootersMenu()
        try await $0.presses("Compact Cards", AXIdentifiers.footerCompactCardsButton, in: .panel)
        try $0.writePanel()
        try $0.writeFootersMenu()
        try await $0.choosesInTheFooter("Compact Cards")
        try $0.writePanel()
        try $0.writeFootersMenu()
        try await $0.choosesInTheFooter("Quit QotaFolio")
        try await $0.choosesInTheFooter("Settings…")
    },
    Scene(name: "open-panel-refresh-now-chosen-and-waited-for", start: five, app: numbers) {
        try await $0.pressesBatteries()
        try await $0.choosesInTheFooter("Refresh Now")
        try $0.writePanel()
        try $0.writeFootersMenu()
        try await $0.choosesInTheFooter("Refreshing…")
        // A card that had numbers has new ones, and so has one that had a failure, one that had both and one that had neither.
        try await $0.refreshEnds(with: ["Work": Usage(week: 48, session: 41, plan: "Max 20x"), "Home": Usage(week: 13), "Spare": Usage(week: 21, plan: "Pro"),
                                        "Last": Usage(week: 63), "Lab": Usage(week: 5)])
        try $0.writePanel()
        try $0.writeFootersMenu()
        try await $0.refreshIsForgotten()
        try await $0.choosesInTheFooter("Refresh Now")
        // Home is hidden, so nothing is said of it.
        try await $0.refreshEnds(with: ["Work": Usage(week: 49, session: 44, plan: "Max 20x"), "Home": Usage(failed: .unavailable),
                                        "Spare": Usage(failed: .unavailable), "Last": Usage(failed: .misconfigured), "Lab": Usage(week: 6)])
        try $0.writePanel()
        try await $0.refreshIsForgotten()
    },
    Scene(name: "open-panel-a-refresh-that-ended-while-the-panel-was-away", start: "The store was asked for a Refresh, as Refresh Now in the batteries' menu asks it, and it runs. " + five, app: numbers,
          before: { $0.store.requestRefreshAll() }) {
        try await $0.refreshEnds(with: ["Work": Usage(week: 48, session: 41, plan: "Max 20x")])
        // The panel's first opening makes its content, which says it.
        try await $0.pressesBatteries()
        try await $0.pressesBatteries()
        try await $0.refreshIsForgotten()
        try await $0.happens("The store is asked for a Refresh, as Refresh Now in the batteries' menu asks it.") { [store = $0.store] in store.requestRefreshAll() }
        try await $0.refreshEnds(with: ["Work": Usage(week: 48, session: 41, plan: "Max 20x")])
        // A later opening does not.
        try await $0.pressesBatteries()
        try await $0.refreshIsForgotten()
        // One that runs as he leaves, and ends as he looks again, is said.
        try await $0.choosesInTheFooter("Refresh Now")
        try await $0.pressesBatteries()
        try await $0.pressesBatteries()
        try await $0.refreshEnds(with: ["Work": Usage(week: 48, session: 41, plan: "Max 20x")])
    },
    Scene(name: "open-panel-with-no-account-while-settings-signs-in", start: "The list is empty, the panel is away, and Settings was never opened.") {
        try await $0.opensSettings()
        try await $0.pressesAdd(in: .settings)
        try await $0.signsIn(in: .sheet)
        try await $0.pressesBatteries()
        try $0.writePanel()
        try $0.writeFootersMenu()
        try await $0.presses("Add your first account…", AXIdentifiers.footerAddAccount, in: .panel)
        try $0.writePanel()
        try await $0.choosesInTheFooter("Refresh Now")
        try await $0.choosesInTheFooter("Settings…")
    },
    Scene(name: "open-panel-a-list-that-cannot-be-read", start: "The saved accounts cannot be read." + away, app: { try await Bench(readable: false, in: $0) }) {
        try await $0.pressesBatteries()
        try $0.writePanel()
        try await $0.presses("Quit QotaFolio", AXIdentifiers.footerQuit, in: .panel)
        try await $0.presses("Open Settings", AXIdentifiers.footerSettings, in: .panel)
    },
    // Only while macOS hides the batteries does the app open the panel in the middle: `AppKitStatusItemSurface.showPanel()`.
    Scene(name: "open-panel-the-batteries-hidden-by-macos", start: "macOS hides the batteries. " + five, app: numbers,
          before: { $0.batteriesAre.now = .hiddenByMenuBarSettings }) { bench in
        try await bench.happens("He opens QotaFolio a second time, which shows the panel.") { bench.controller.showUnanchored(from: bench.batteries) }
        try bench.writePanel()
        try await bench.presses("Open…", "Open…", in: .panel)
        // The row stands above a question and above a sign-in too.
        try await bench.asks(.remove(try bench.account("Work")), "Remove Account")
        try bench.writePanel()
        try await bench.presses("Cancel", AXIdentifiers.removeCancel, in: .panel)
        try await bench.pressesAdd(in: .panel)
        try bench.writePanel()
        try await bench.batteriesAre(.placed, "He turns them on, and macOS shows the batteries.")
        try bench.writePanel()
        try await bench.presses("Cancel", AXIdentifiers.authCancel, in: .panel)
        try await bench.batteriesAre(.hiddenByMenuBarSettings, "He turns them off again, and macOS hides the batteries.")
        try bench.writePanel()
    },
    Scene(name: "open-panel-which-click-and-key-is-a-way-out", start: five, app: numbers) { bench in
        try await bench.pressesBatteries()
        let panel = bench.panel!, other = bench.window(), child = bench.window(hangingFrom: panel), sheet = bench.window(hangingFrom: panel, asSheet: true)
        let below = bench.window(hangingFrom: sheet)
        for (window, words) in [(panel, "the panel"), (child, "a window that hangs from the panel"), (sheet, "a sheet on the panel"),
                                (below, "a window that hangs from a sheet on the panel"), (other, "another window of QotaFolio")] {
            try await bench.sends(bench.key("a", 0, in: window), "He types a letter in \(words).")
            for (button, type) in [("", NSEvent.EventType.leftMouseDown), (" with the right button", .rightMouseDown), (" with a third button", .otherMouseDown)] {
                try await bench.sends(bench.mouse(in: window, type), "He clicks in \(words)\(button).")
            }
            try await bench.sends(bench.key("\u{1b}", 53, in: window), "He presses Escape in \(words).")
        }
        try await bench.sends(bench.mouse(in: bench.bar), "He clicks on the batteries, and their own action is not run here.")
        try await bench.sends(bench.mouse(in: bench.bar, .rightMouseDown), "He clicks on the batteries with the right button, and their own action is not run here.")
        try await bench.sends(bench.mouse(in: bench.bar, at: NSPoint(x: 60, y: 5)), "He clicks in the batteries' window, beside their button.")
    },
    Scene(name: "open-panel-the-window-that-the-controller-makes", start: "The list is empty, the panel is away, and Settings was never opened. The Mac does not ask for less motion.") { bench in
        let macs = HeldMotion.hold(false)
        defer { HeldMotion.giveBack(macs) }
        try await bench.pressesBatteries()
        bench.writeWindow()
        try await bench.pressesBatteries()
        for look in [QotaFolioAppearance.dark, .light, .system] {
            try await bench.looks(look)
            try await bench.pressesBatteries()
            bench.writeWindow()
            try await bench.pressesBatteries()
        }
        _ = HeldMotion.hold(true)
        try await bench.happens("The Mac asks for less motion.") {}
        try await bench.pressesBatteries()
        bench.writeWindow()
    },
]
