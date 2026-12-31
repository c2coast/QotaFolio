import AppKit
import Kit
@testable import QotaFolioKit

// The panel on a screen with little room under the menu bar, on the bench of tools/signin-places. The app's own function
// places the panel's real window here, as at each showing, and the real controller has handed the content its height. So this
// says that the window stays as high as it was made, which no picture and no test holds: a picture's window is the tool's.

/// The screen that the app asks macOS about, as this process alone hears of it while the panel is placed.
@MainActor enum HeldScreen {
    /// Does what it is given while the slab has this much room under the button, or under the menu bar: 6 points lie between that
    /// and the slab, and 8 between the slab and the screen's end. Both the button and the menu bar end at zero.
    static func whileRoomIs(_ room: Double, under button: NSStatusBarButton?, _ does: () -> Void) {
        let asked = class_getInstanceMethod(NSScreen.self, #selector(getter: NSScreen.visibleFrame))!
        let below = button.flatMap { button in button.window?.convertToScreen(button.convert(button.bounds, to: nil)).minY } ?? 0
        let answer: @convention(block) (AnyObject) -> NSRect = { _ in NSRect(x: 0, y: below - 6 - room - 8, width: 1440, height: 6 + room + 8) }
        let macs = method_setImplementation(asked, imp_implementationWithBlock(answer))
        defer { method_setImplementation(asked, macs) }
        does()
    }
}

extension Bench {
    /// The panel is away, and the screen it is shown on next leaves the slab this much room.
    fileprivate func screenLeaves(_ points: Double) async throws {
        guard !NSScreen.screens.isEmpty else { throw NotDone("this Mac has no display, and the app's function asks for a screen") }
        try await happens("The panel's next screen leaves the slab \(Int(points)) points.") { room = points }
    }

    /// Writes how high the window lets the slab be, how high the slab is, and how far above the lowest end that the slab may have
    /// each of these buttons ends. It does not play on when a button is past that end, because the person has then lost it.
    fileprivate func writeHeights(_ buttons: KeyValuePairs<String, String>) throws {
        guard let panel, let content = panel.contentView else { throw NotDone("the panel has no window") }
        let shadow = PanelLayout.shadowRoom, end = panel.frame.minY + shadow.bottom
        record.stands("the window has room for a slab of \(Int(panel.frame.height - shadow.top - shadow.bottom)) points, and the slab is \(Int(content.fittingSize.height - shadow.top)) high")
        for (name, id) in buttons {
            guard let button = try elements(.panel).first(where: { identifier($0) == id }) else { throw NotDone("\(name) is not in the panel") }
            let frame: NSRect = button.accessibilityFrame?() ?? .zero
            guard frame.height > 0, frame.minY >= end else { throw NotDone("\(name) is \(Int(end - frame.minY)) points past the slab's end") }
            record.stands("\(name) ends \(Int(frame.minY - end)) points above the lowest end that the slab may have")
        }
    }

    /// Presses the list's last card, which opens it, and writes where it ends once the list has scrolled to it. Then he closes it.
    fileprivate func opensTheLastCard(_ name: String) async throws {
        let id = AXIdentifiers.accountSummary(try account(name))
        try await presses("the card of \(name)", id, in: .panel)
        try await Task.sleep(for: .milliseconds(900))
        guard let card = try elements(.panel).first(where: { identifier($0) == id }), let panel else { throw NotDone("\(name) has no card") }
        // The footer is 44 points high: a line of 28 with 6 above it and 10 under it.
        let above = (card.accessibilityFrame?() ?? .zero).minY - (panel.frame.minY + PanelLayout.shadowRoom.bottom + 44)
        guard above >= 0 else { throw NotDone("the card of \(name) ends \(Int(-above)) points under the footer's top") }
        record.stands("the card of \(name) ends \(Int(above)) points above the footer")
        try await presses("the card of \(name)", id, in: .panel)
    }
}

private let footer: KeyValuePairs = ["the footer's …": AXIdentifiers.footerMore]

@MainActor let onAShortScreen: [Scene] = [
    Scene(name: "open-panel-on-a-screen-with-little-room",
          start: "The list has twenty accounts that wait for their first reading. The panel is away, and Settings was never opened.",
          app: { try await Bench(accounts: (1...20).map { "Account \($0)" }, usage: ["Account 1": Usage()], in: $0) }) { bench in
        let first = try bench.account("Account 1")
        try await bench.screenLeaves(551)
        try await bench.pressesBatteries()
        try bench.writeHeights(footer)
        try await bench.opensTheLastCard("Account 20")
        // The question about an account stands in the cards' place.
        try await bench.asks(.rename(first), "Rename…")
        try bench.writeHeights(["Cancel": AXIdentifiers.renameCancel, "Save": AXIdentifiers.renameSave])
        try await bench.presses("Cancel", AXIdentifiers.renameCancel, in: .panel)
        try await bench.batteriesAre(.hiddenByMenuBarSettings, "macOS hides the batteries, and the row that says so stands above the cards.")
        try bench.writeHeights(footer)
        try await bench.opensTheLastCard("Account 20")
        try await bench.asks(.remove(first), "Remove Account")
        try bench.writeHeights(["Cancel": AXIdentifiers.removeCancel])
        try await bench.presses("Cancel", AXIdentifiers.removeCancel, in: .panel)
        try await bench.batteriesAre(.placed, "macOS shows the batteries.")
        try await bench.pressesBatteries()
        // The panel's window and content are made once, and serve every screen after the first.
        for room in [786.0, 606, 160, 551] {
            try await bench.screenLeaves(room)
            try await bench.pressesBatteries()
            try bench.writeHeights(footer)
            try await bench.pressesBatteries()
        }
    },
    // Under the row a removal is 327 points high and the form for a new account more, so on this screen each loses its top.
    Scene(name: "open-panel-a-question-and-a-sign-in-higher-than-the-screens-room",
          start: "macOS hides the batteries. The list has two accounts that wait for their first reading. The panel is away, and Settings was never opened.",
          app: { try await Bench(accounts: ["Work", "Home"], usage: ["Work": Usage()], in: $0) }, before: { $0.batteriesAre.now = .hiddenByMenuBarSettings }) { bench in
        try await bench.screenLeaves(300)
        try await bench.happens("He opens QotaFolio a second time, which shows the panel.") { bench.controller.showUnanchored(from: bench.batteries) }
        try bench.writeHeights(footer)
        try await bench.asks(.remove(try bench.account("Work")), "Remove Account")
        try bench.writeHeights(["Cancel": AXIdentifiers.removeCancel])
        try await bench.presses("Cancel", AXIdentifiers.removeCancel, in: .panel)
        try await bench.pressesAdd(in: .panel)
        try bench.writeHeights(["Cancel": AXIdentifiers.authCancel, "Continue": AXIdentifiers.authContinue])
    },
]
