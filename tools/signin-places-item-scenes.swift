import AppKit
import Kit
@testable import QotaFolioKit

// What the batteries in the menu bar are told and do, on the bench of tools/signin-places: as QotaFolio starts and macOS places or
// refuses them, as a person clicks them, presses the panel's key or opens QotaFolio again, as what they show changes, and as they
// go. Each scenario's name begins with item-.

extension Bench {
    /// Writes down what happens, does it, waits for rest and says how things stand, the item too.
    fileprivate func itemHappens(_ what: String, _ does: (BenchItem) async throws -> Void) async throws {
        guard let item else { throw NotDone("no item was made") }
        try await happens(what) { try await does(item) }
        record.stands("the item's window: \(item.place). Its controller says that macOS's answer is: \(item.controller.menuBarPlacement)")
    }

    /// The lines of `ProductionAppRuntime.make(on:)` that make the item and hand it the panel.
    fileprivate func makesItem() { item = BenchItem(on: self) }

    /// The item is made, and macOS has put it on the bar and said so.
    fileprivate func startsPlaced() async throws {
        makesItem()
        _ = item!.givesWindow(Measured.settled)
        try await passes(.milliseconds(250), "")
    }

    /// Time passes on the bench's clock, and what is due is done.
    fileprivate func passes(_ time: Duration, _ words: String) async throws {
        try await itemHappens(words) {
            clock.advance(by: time)
            $0.timePassed()
        }
    }

    fileprivate func givesWindow(_ frame: NSRect, _ words: String) async throws { try await itemHappens(words) { _ = $0.givesWindow(frame) } }

    fileprivate func movesWindow(to frame: NSRect, after time: Duration, _ words: String) async throws {
        try await itemHappens("\(words), \(Int(time / .milliseconds(1))) milliseconds on.") {
            clock.advance(by: time)
            $0.timePassed()
            $0.window!.setFrame(frame, display: false)
        }
    }

    /// A click: the panel's monitor has the press first, and the button acts as the press is let go. A real click reaches the button
    /// only where the monitor gives the press back, the button is enabled and the window finds the button under the press.
    fileprivate func clicksTheBatteries(_ words: String, right: Bool = false, with modifiers: NSEvent.ModifierFlags = []) async throws {
        try await itemHappens(words) {
            let press = mouse(in: $0.window!, right ? .rightMouseDown : .leftMouseDown, with: modifiers)
            if let here, here.handler(press) == nil { throw NotDone("the panel's monitor did not give the press on the batteries back") }
            guard $0.button.isEnabled else { throw NotDone("the batteries' button is not enabled") }
            // hitTest takes a point of the view around the one that it is asked of.
            let content = $0.window!.contentView!
            guard content.hitTest(content.superview!.convert(press.locationInWindow, from: nil)) === $0.button
            else { throw NotDone("the window does not find the batteries' button under the press") }
            $0.lastEvent = mouse(in: $0.window!, right ? .rightMouseUp : .leftMouseUp, with: modifiers)
            guard $0.button.sendAction($0.button.action, to: $0.button.target) else { throw NotDone("nothing took the button's action") }
        }
    }

    /// macOS tells the menu's delegate, which is the item's own code.
    fileprivate func closesTheMenu() async throws {
        try await itemHappens("He closes the menu and chooses nothing.") { $0.menu.delegate?.menuDidClose?($0.menu) }
    }

    /// The line that `ProductionAppRuntime` has the panel's shortcut call.
    fileprivate func pressesTheKey() async throws { try await itemHappens("He presses the panel's key.") { $0.controller.togglePanel() } }

    /// The line of `ProductionAppRuntime.revealPrimarySurface()`.
    fileprivate func opensAgain() async throws { try await itemHappens("He opens QotaFolio a second time.") { $0.controller.showPanel() } }

    fileprivate func barTurns(dark: Bool) async throws {
        try await itemHappens("The menu bar turns \(dark ? "dark" : "light").") { $0.button.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
    }

    fileprivate func setsForTheEyes(_ words: String, _ sets: (BenchItem) -> Void) async throws {
        try await itemHappens(words) {
            sets($0)
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: NSWorkspace.shared)
        }
    }

    fileprivate func reads(_ usage: Usage, of name: String) async throws {
        try await itemHappens("The store hands out a new reading of \(name).") { _ in store.hands(out: usage, of: try account(name)) }
    }

    fileprivate func hides(_ name: String, _ hidden: Bool) async throws {
        try await itemHappens("He \(hidden ? "hides" : "shows") the account \(name) on Settings.") { _ in visibility.setVisible(!hidden, for: try account(name)) }
    }

    fileprivate func chooses(_ shows: StripShows) async throws {
        try await itemHappens("He chooses the \(shows.rawValue) for the batteries on Settings.") { _ in stripShows.shows = shows }
    }

    /// Whether the panel has the row that says that macOS hides the batteries.
    fileprivate func writeRow() throws {
        let row = try elements(.panel).contains { identifier($0) == AXIdentifiers.menuBarPlacementAdvisory }
        record.stands("the panel \(row ? "has the row" : "has no row") about hidden batteries")
    }

    /// The button as the item's code set it up, read from the button.
    fileprivate func writeButton() {
        guard let button = item?.button else { return }
        let acts = button.sendAction(on: [])
        button.sendAction(on: NSEvent.EventTypeMask(rawValue: UInt64(acts)))
        let events: [(NSEvent.EventTypeMask, String)] = [(.leftMouseDown, "the left button is pressed"), (.leftMouseUp, "the left button is let go"),
                                                         (.rightMouseDown, "the right button is pressed"), (.rightMouseUp, "the right button is let go")]
        record.stands("the button's title: '\(button.title)'. It shows the picture alone: \(button.imagePosition == .imageOnly), at its own size: \(button.imageScaling == .scaleNone)")
        record.stands("it acts as: \(events.filter { NSEvent.EventTypeMask(rawValue: UInt64(acts)).contains($0.0) }.map(\.1))")
        record.stands("its hint for VoiceOver: \(button.accessibilityHelp() ?? "none"), its identifier: \(button.accessibilityIdentifier())")
    }

    /// What is heard after the item was given back: a notice of its window, another look, a setting, a reading, a wait and the two
    /// ways to the panel that need no click.
    fileprivate func hearsMore() async throws {
        try await movesWindow(to: Measured.settled.offsetBy(dx: -40, dy: 0), after: .milliseconds(10), "macOS moves the item's window")
        try await givesWindow(Measured.settled, "macOS gives the item another window.")
        try await barTurns(dark: true)
        try await setsForTheEyes("He switches Increase Contrast on.") { $0.increasesContrast = true }
        try await reads(Usage(week: 70, session: 50), of: "Work")
        try await hides("Spare", true)
        try await pressesTheKey()
        try await opensAgain()
        try await passes(.seconds(48 * 3600), "Two days pass.")
    }
}

/// The frames of the item's window that were measured on a Mac, as macOS placed an item, and on another as it refused one.
private enum Measured {
    static let unsized = NSRect(x: 0, y: 0, width: 130, height: 0)
    static let passing = NSRect(x: 0, y: -22, width: 130, height: 22)
    static let first = NSRect(x: 1401, y: 870, width: 130, height: 30)
    static let passingAgain = NSRect(x: 0, y: -15, width: 130, height: 30)
    static let settled = NSRect(x: 739, y: 870, width: 130, height: 30)
    static let refused = NSRect(x: 0, y: -17, width: 130, height: 22)
}

private let accounts = "It is Thursday, five past two in London. Work was read at 13:50: its week, which resets on Friday at 13:00, has 53 left, and its session, which resets "
    + "at 16:45, has 62. Home, which is hidden, was read at 14:05. Spare was never read, and at 14:05 its provider could not be reached."
private let placed = " QotaFolio runs, and macOS has put the batteries on the bar. The panel is away, and Settings was never opened."
private let starting = " QotaFolio has not made its item yet. The panel is away, and Settings was never opened."
@MainActor private func three(_ scratch: URL) async throws -> Bench {
    try await Bench(accounts: ["Work", "Home", "Spare"], hidden: ["Home"], usage: [
        "Work": Usage(week: 47, session: 38, lastRead: 15 * 60), "Home": Usage(week: 12, lastRead: 0), "Spare": Usage(failed: .unavailable),
    ], in: scratch)
}

/// What the batteries in the menu bar are told and do.
@MainActor let theItem: [Scene] = [
    Scene(name: "item-macos-puts-it-on-the-bar", start: accounts + starting, app: three) { bench in
        try await bench.happens("QotaFolio starts, and makes its item.") { bench.makesItem() }
        bench.writeButton()
        try await bench.givesWindow(Measured.unsized, "macOS gives the item a window, which has no height yet.")
        try await bench.movesWindow(to: Measured.passing, after: .milliseconds(40), "macOS moves it below the screen, at the height of a refused one")
        try await bench.movesWindow(to: Measured.first, after: .milliseconds(40), "macOS moves it onto the bar, at the far right")
        try await bench.movesWindow(to: Measured.passingAgain, after: .milliseconds(20), "macOS moves it below the screen again")
        try await bench.movesWindow(to: Measured.settled, after: .milliseconds(20), "macOS moves it to its place on the bar")
        try await bench.passes(.milliseconds(249), "249 milliseconds pass.")
        try await bench.passes(.milliseconds(1), "One more passes.")
        // The notices are of the window that the item has, and no longer of one that it had.
        let before = bench.item!.window!
        try await bench.givesWindow(Measured.settled, "macOS gives the item another window.")
        try await bench.passes(.milliseconds(250), "A quarter of a second passes.")
        try await bench.happens("The window that it had before moves.") { before.setFrame(Measured.refused, display: false) }
        try await bench.movesWindow(to: Measured.first, after: .milliseconds(10), "The window that it has moves")
        try await bench.passes(.milliseconds(250), "A quarter of a second passes.")
    },
    Scene(name: "item-macos-refuses-it", start: accounts + starting, app: three) { bench in
        try await bench.happens("QotaFolio starts, and makes its item.") { bench.makesItem() }
        try await bench.givesWindow(Measured.unsized, "macOS gives the item a window, which has no height yet.")
        // The row comes into a panel that was opened before the answer.
        try await bench.opensAgain()
        try bench.writeRow()
        try await bench.movesWindow(to: Measured.refused, after: .milliseconds(40), "macOS refuses the item, and its window is below the screen")
        try await bench.passes(.milliseconds(250), "A quarter of a second passes.")
        try bench.writeRow()
        try await bench.pressesTheKey()
        try await bench.opensAgain()
        try bench.writeRow()
        try await bench.pressesTheKey()
        try await bench.pressesTheKey()
        try bench.writeRow()
        try await bench.movesWindow(to: Measured.settled, after: .seconds(60), "He turns the batteries on in System Settings, and macOS puts them on the bar")
        try await bench.passes(.milliseconds(250), "A quarter of a second passes.")
        try bench.writeRow()
        try await bench.pressesTheKey()
        try await bench.opensAgain()
    },
    Scene(name: "item-clicked-and-clicked-again", start: accounts + placed, app: three, before: { try await $0.startsPlaced() }) {
        try await $0.clicksTheBatteries("He clicks the batteries.")
        try await $0.clicksTheBatteries("He clicks the batteries again.")
    },
    Scene(name: "item-right-clicked-and-control-clicked", start: accounts + placed, app: three, before: { try await $0.startsPlaced() }) {
        try await $0.clicksTheBatteries("He clicks the batteries with the right button.", right: true)
        try await $0.closesTheMenu()
        try await $0.clicksTheBatteries("He clicks the batteries with Control down.", with: .control)
        try await $0.closesTheMenu()
        try await $0.clicksTheBatteries("He clicks the batteries.")
        try await $0.clicksTheBatteries("He clicks the batteries with the right button.", right: true)
        try await $0.closesTheMenu()
    },
    Scene(name: "item-the-key-opens-the-panel-and-puts-it-away", start: accounts + placed, app: three, before: { try await $0.startsPlaced() }) {
        try await $0.pressesTheKey()
        try await $0.pressesTheKey()
    },
    Scene(name: "item-a-second-launch-before-macos-has-answered", start: accounts + starting, app: three) { bench in
        try await bench.happens("QotaFolio starts, and makes its item.") { bench.makesItem() }
        try await bench.opensAgain()
        try bench.writeRow()
        // Opened already, it stays.
        try await bench.opensAgain()
    },
    Scene(name: "item-the-bar-turns-dark-and-the-eyes-settings-change", start: accounts + placed, app: three, before: { try await $0.startsPlaced() }) {
        try await $0.barTurns(dark: true)
        try await $0.barTurns(dark: false)
        try await $0.setsForTheEyes("He switches Increase Contrast on.") { $0.increasesContrast = true }
        try await $0.setsForTheEyes("He switches Differentiate Without Colour on too.") { $0.differentiatesWithoutColour = true }
        try await $0.setsForTheEyes("He switches Increase Contrast off.") { $0.increasesContrast = false }
        try await $0.barTurns(dark: true)
    },
    Scene(name: "item-a-reading-after-the-bar-turned-dark", start: accounts + placed, app: three, before: { try await $0.startsPlaced() }) {
        try await $0.barTurns(dark: true)
        // The panel's opening makes the strip again, and nothing in it is new.
        try await $0.pressesTheKey()
        try await $0.pressesTheKey()
        try await $0.reads(Usage(week: 48, session: 41), of: "Work")
        try await $0.barTurns(dark: false)
        try await $0.reads(Usage(week: 49, session: 44), of: "Work")
    },
    Scene(name: "item-what-makes-the-strip-again", start: accounts + placed, app: three, before: { try await $0.startsPlaced() }) { bench in
        try await bench.reads(Usage(week: 48, session: 41), of: "Work")
        try await bench.hides("Spare", true)
        try await bench.hides("Spare", false)
        try await bench.chooses(.session)
        try await bench.chooses(.week)
        try await bench.pressesTheKey()
        try await bench.pressesTheKey()
        try await bench.itemHappens("In one turn he chooses the session and hides the account Spare.") { _ in
            bench.stripShows.shows = .session
            bench.visibility.setVisible(false, for: try bench.account("Spare"))
        }
        // A change of the list that cannot be written makes the list unreadable.
        try await bench.itemHappens("The list breaks, and then the account Work is renamed.") { _ in
            try bench.recorder!.close()
            bench.catalog.rename(try bench.account("Work"), to: "Office")
            await bench.catalog.drainPendingCommits()
        }
    },
    Scene(name: "item-a-limits-reset-passes", start: accounts + starting, app: three) { bench in
        try await bench.happens("QotaFolio starts, and makes its item.") { bench.makesItem() }
        try await bench.givesWindow(Measured.settled, "macOS puts the item on the bar.")
        try await bench.passes(.milliseconds(250), "A quarter of a second passes.")
        // It is 14:05:30.25, so 29 minutes 29.75 seconds bring it to 14:35.
        try await bench.passes(.milliseconds(1_769_750), "It is 14:35.")
        try await bench.reads(Usage(week: 48, session: 41, sessionEnds: Afternoon.moment.addingTimeInterval(3 * 3600 + 25 * 60)), of: "Work")
        try await bench.reads(Usage(week: 49, session: 44, sessionEnds: Afternoon.moment.addingTimeInterval(3 * 3600 + 25 * 60)), of: "Work")
        try await bench.passes(.seconds(10_499), "It is a second before half past five.")
        try await bench.passes(.seconds(1), "It is half past five, and the session of Work resets.")
        try await bench.passes(.seconds(19 * 3600 + 30 * 60), "It is Friday at one, and the week of Work resets.")
    },
    Scene(name: "item-quits-and-hears-more", start: accounts + placed, app: three, before: { try await $0.startsPlaced() }) { bench in
        try await bench.clicksTheBatteries("He clicks the batteries.")
        try await bench.movesWindow(to: Measured.first, after: .milliseconds(10), "macOS moves the item's window")
        try await bench.quits()
        // The last line of `ProductionAppRuntime.beginOrdinaryTermination()`.
        try await bench.itemHappens("The quit takes the item away.") { $0.controller.remove(forgettingPlace: false) }
        try await bench.hearsMore()
    },
    Scene(name: "item-uninstalled-and-hears-more", start: accounts + placed, app: three, before: { try await $0.startsPlaced() }) { bench in
        try await bench.movesWindow(to: Measured.first, after: .milliseconds(10), "macOS moves the item's window")
        // The step of the removal that `ProductionAppRuntime` hands Uninstall.
        try await bench.itemHappens("Uninstall takes the item away.") { $0.controller.remove(forgettingPlace: true) }
        try await bench.hearsMore()
    },
]
