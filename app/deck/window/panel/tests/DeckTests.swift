// The Deck with its page: the reader of the window list, the push, the smallest sizes the page gives, a change of
// look, and a page whose process ends. The page is deck/, shown the recordings' cards; no panel is ordered in.
import AppKit
import CoreGraphics
@testable import DeckPanel
import DeckHost
import DeckProof
import DeckWindow
import Foundation
import ITerm2
import Testing

@MainActor
@Suite("The Deck and its page")
struct DeckTests {
    @Test("The reader keeps what it needs of each window, in the list's order, and never a name")
    func reader() {
        // The shape of a list this Mac gave: iTerm2's window, one of its strips, its layer-103 helper, a record with no
        // bounds, and another app's window.
        let bounds = { (x: Int, y: Int, w: Int, h: Int) in ["X": x, "Y": y, "Width": w, "Height": h] as NSDictionary }
        let info: [[String: Any]] = [
            ["kCGWindowNumber": 5, "kCGWindowOwnerPID": 42, "kCGWindowLayer": 103, "kCGWindowBounds": bounds(1600, 30, 297, 62), "kCGWindowAlpha": 0.1, "kCGWindowIsOnscreen": true],
            ["kCGWindowNumber": 7, "kCGWindowOwnerPID": 42, "kCGWindowLayer": 0, "kCGWindowBounds": bounds(28, 120, 1864, 932), "kCGWindowAlpha": 1, "kCGWindowIsOnscreen": true, "kCGWindowName": "a title"],
            ["kCGWindowNumber": 9, "kCGWindowOwnerPID": 42, "kCGWindowLayer": 0],
            ["kCGWindowNumber": 8, "kCGWindowOwnerPID": 42, "kCGWindowLayer": 0, "kCGWindowBounds": bounds(0, -30, 1920, 30), "kCGWindowAlpha": 1],
            ["kCGWindowNumber": 3, "kCGWindowOwnerPID": 77, "kCGWindowLayer": 0, "kCGWindowBounds": bounds(200, 200, 800, 600), "kCGWindowIsOnscreen": false],
        ]
        let expected = [
            WindowRecord(number: WindowNumber(5), owner: 42, layer: 103, bounds: CGRect(x: 1600, y: 30, width: 297, height: 62), alpha: 0.1, isOnScreen: true, order: 0),
            WindowRecord(number: WindowNumber(7), owner: 42, layer: 0, bounds: CGRect(x: 28, y: 120, width: 1864, height: 932), alpha: 1, isOnScreen: true, order: 1),
            WindowRecord(number: WindowNumber(8), owner: 42, layer: 0, bounds: CGRect(x: 0, y: -30, width: 1920, height: 30), alpha: 1, isOnScreen: true, order: 3),
            WindowRecord(number: WindowNumber(3), owner: 77, layer: 0, bounds: CGRect(x: 200, y: 200, width: 800, height: 600), alpha: 1, isOnScreen: false, order: 4),
        ]
        let records = WindowReader.records(info)
        #expect(records == expected)
        // Its front window is the real one, not the helper or the strip.
        #expect(WindowList(records, owner: 42).front?.number == WindowNumber(7))
    }

    @Test("Nothing is pushed until the Deck shows over its window, and then the newest cards, once")
    func pushes() async throws {
        let world = World()
        let deck = world.deck()
        try await deck.load()
        deck.offer(try World.cards("cards-3"))
        deck.displayFrame()
        #expect(deck.pushing == nil)
        deck.offer(try World.cards("cards-5"))
        deck.show()
        deck.displayFrame()
        await deck.pushing?.value
        deck.displayFrame()
        await deck.pushing?.value
        #expect(deck.pushed == 1)
        let shown: Int = try await deck.host.ask("return document.querySelectorAll('[data-card]').length")
        #expect(shown == 5)
        world.end()
    }

    @Test("The page's smallest sizes for the cards set the Deck's frame: it grows about its bottom centre to hold one")
    func smallestFromPage() async throws {
        let world = World()
        // A window of 400 by 600 at 100,100. Home is 268 by 180, its right at 484 and its bottom at 116.
        world.windows = [World.record(CGRect(x: 100, y: 380, width: 400, height: 600))]
        let deck = world.deck()
        try await deck.load()
        deck.show()
        #expect(deck.frame == CGRect(x: 216, y: 116, width: 268, height: 180))
        deck.offer(try World.cards("cards-5"))
        deck.displayFrame()
        await deck.pushing?.value
        // Five cards: 108 by 278 and 508 by 62. Home grows to 268 by 278, of area 74,504, or 508 by 180, of 91,440.
        #expect(deck.smallest == Smallest(CGSize(width: 108, height: 278), [CGSize(width: 508, height: 62)]))
        #expect(deck.frame == CGRect(x: 216, y: 116, width: 268, height: 278))
        world.end()
    }

    @Test("A change of the Mac's look reaches the glass and the page")
    func look() async throws {
        let world = World()
        let deck = world.deck()
        try await deck.load()
        world.look = Look(.dark, moreContrast: true, lessMotion: true)
        await deck.lookChanged()
        #expect(deck.host.look == Look(.dark, moreContrast: true, lessMotion: true))
        #expect(deck.panel.appearance?.name == .darkAqua)
        let page: [String] = try await deck.host.ask(
            "return [String(matchMedia('(prefers-color-scheme: dark)').matches), document.documentElement.dataset.contrast ?? '']")
        #expect(page == ["true", "more"])
        world.end()
    }

    @Test("When the page's process ends, the Deck loads it again and pushes the newest cards")
    func pageEnds() async throws {
        let world = World()
        let deck = world.deck()
        try await deck.load()
        deck.show()
        deck.offer(try World.cards("cards-3"))
        deck.displayFrame()
        await deck.pushing?.value
        deck.offer(try World.cards("cards-8"))
        // The page's process killed, as the system ends it when it takes back memory.
        let process = try #require(deck.host.view.value(forKey: "_webProcessIdentifier") as? Int32)
        try #require(process > 0 && kill(process, SIGKILL) == 0)
        for _ in 0..<200 where deck.reloading == nil { try await Task.sleep(for: .milliseconds(10)) }
        await deck.reloading?.value
        await deck.pushing?.value
        let shown: Int = try await deck.host.ask("return document.querySelectorAll('[data-card]').length")
        #expect(shown == 8)
        world.end()
    }

    @Test("When the page's process ends and the page does not load again, the Deck leaves the screen")
    func pageEndsForGood() async throws {
        let world = World()
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "deck-page-\(UUID().uuidString.prefix(8))")
        try FileManager.default.copyItem(at: Proof.page, to: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let deck = WindowDeck(window: World.window, page: folder, preferences: world.preferences, mac: world.mac)
        try await deck.load()
        deck.show()
        deck.offer(try World.cards("cards-3"))
        deck.displayFrame()
        await deck.pushing?.value
        #expect(deck.order != .out)
        try FileManager.default.removeItem(at: folder.appending(path: "index.html"))
        let process = try #require(deck.host.view.value(forKey: "_webProcessIdentifier") as? Int32)
        try #require(process > 0 && kill(process, SIGKILL) == 0)
        for _ in 0..<200 where deck.reloading == nil { try await Task.sleep(for: .milliseconds(10)) }
        await deck.reloading?.value
        #expect(deck.order == .out)
        world.end()
    }

    @Test("A page whose process ends again within ten seconds is not loaded again, and the Deck leaves the screen")
    func pageEndsTwice() async throws {
        let world = World()
        let deck = world.deck()
        try await deck.load()
        deck.show()
        deck.offer(try World.cards("cards-3"))
        deck.displayFrame()
        await deck.pushing?.value
        let first = try #require(deck.host.view.value(forKey: "_webProcessIdentifier") as? Int32)
        try #require(first > 0 && kill(first, SIGKILL) == 0)
        for _ in 0..<200 where deck.reloading == nil { try await Task.sleep(for: .milliseconds(10)) }
        let reload = deck.reloading
        await reload?.value
        #expect(deck.order == .at(.floating), "the first end loads the page again")
        world.time += .seconds(9)
        let second = try #require(deck.host.view.value(forKey: "_webProcessIdentifier") as? Int32)
        try #require(second > 0 && second != first && kill(second, SIGKILL) == 0)
        for _ in 0..<200 where deck.order != .out { try await Task.sleep(for: .milliseconds(10)) }
        #expect(deck.order == .out)
        #expect(deck.reloading == reload, "the second end loads nothing")
        world.end()
    }
}
