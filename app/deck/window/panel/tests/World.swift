// What the panel's tests share: a Mac written by hand, whose window list, clock, mouse and look the test sets, and
// whose order records what the Deck told it and puts nothing on screen. A preferences store of the test's own, in the
// temporary folder.
import AppKit
@testable import DeckPanel
import DeckHost
import DeckProof
import DeckWindow
import Foundation
import ITerm2
import Kit

/// A screen of 1920 by 1080, and iTerm2's window 7 of 1000 by 600 with its bottom left at 100,100. The window list
/// gives it from the top left, so its top is at 1080 - 700 = 380.
@MainActor
final class World {
    static let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    static let window = WindowNumber(7)
    static let iTerm2: pid_t = 42

    var windows = [World.record(CGRect(x: 100, y: 380, width: 1000, height: 600))]
    var itermIsActive = true
    var mouse = CGPoint.zero
    var mouseIsDown = false
    var look = Look(lessMotion: true)
    var time = Duration.zero
    private(set) var orders: [Order] = []
    let preferences: UserDefaults
    /// The test's own folder. A suite named by a path is the file at that path, so the preferences never reach
    /// ~/Library/Preferences, where a suite named by a word stays as an empty file after the test.
    private let folder = FileManager.default.temporaryDirectory.appending(path: "deck-panel-tests-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() {
        preferences = UserDefaults(suiteName: folder.appending(path: "preferences").path)!
    }

    /// Forgets the test's preferences, with their folder.
    func end() {
        try? FileManager.default.removeItem(at: folder)
    }

    static func record(_ bounds: CGRect, number: WindowNumber = window, order: Int = 0) -> WindowRecord {
        WindowRecord(number: number, owner: iTerm2, layer: 0, bounds: bounds, isOnScreen: true, order: order)
    }

    var mac: Mac {
        Mac(
            now: { [unowned self] in time },
            windows: { [unowned self] in windows },
            itermIsActive: { [unowned self] in itermIsActive },
            mouseIsDown: { [unowned self] in mouseIsDown },
            mouse: { [unowned self] in mouse },
            primaryHeight: { 1080 },
            visibleFrame: { _ in World.screen },
            look: { [unowned self] in look },
            order: { [unowned self] _, order, _ in orders.append(order) })
    }

    /// A Deck over the window, on the Deck's page in deck/, that the test holds.
    func deck() -> WindowDeck {
        WindowDeck(window: Self.window, page: Proof.page, preferences: preferences, mac: mac)
    }

    /// The place the Deck's memory keeps, or nil for home.
    var kept: Place? {
        DeckMemory(stored: preferences.data(forKey: DeckMemory.key))[.window]
    }

    /// The busy cards of a recording.
    static func cards(_ name: String) throws -> Kit.Cards {
        let recording = try Recording(folder: Proof.recording(name))
        return recording.cards(after: try recording.post(.busy))
    }
}

/// A left mouse event at a point in the panel, as the grip gets it.
func mouse(_ type: NSEvent.EventType, at point: CGPoint, clicks: Int = 1) -> NSEvent {
    NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
        clickCount: clicks, pressure: 1)!
}
