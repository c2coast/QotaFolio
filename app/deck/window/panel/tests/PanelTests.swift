// The panel and the grip: the panel never takes the keyboard, the grip takes every mouse event so the page gets
// none, and a press at each zone reaches its rule: a move, a resize of an edge or a corner, a snap home, a
// double-click home, and the place kept. Every expected frame is worked out by hand from World's window.
import AppKit
@testable import DeckPanel
import DeckWindow
import Foundation
import Testing

@MainActor
@Suite("The Deck's panel and its grip")
struct PanelTests {
    /// Home in World's window: 670 by 180, its right at 1100 - 16 and its bottom at 100 + 16.
    static let home = CGRect(x: 414, y: 116, width: 670, height: 180)

    @Test("The panel never becomes key or main, and never activates the app")
    func neverKey() {
        let world = World()
        let deck = world.deck()
        #expect(!deck.panel.canBecomeKey)
        #expect(!deck.panel.canBecomeMain)
        #expect(deck.panel.styleMask.contains(.nonactivatingPanel))
        #expect(!deck.panel.hidesOnDeactivate)
    }

    @Test("The Deck shows at home over its window, floating while iTerm2 is active, and normal above its window when not")
    func showsAtHome() {
        let world = World()
        let deck = world.deck()
        deck.show()
        #expect(deck.frame == Self.home)
        #expect(world.orders == [.at(.floating)])
        world.itermIsActive = false
        deck.noticed()
        #expect(world.orders == [.at(.floating), .at(.normal(above: World.window))])
        world.windows = []
        deck.tick()
        #expect(world.orders.last == .out)
        world.end()
    }

    @Test("Every point of the Deck is the grip's, so the page under it gets no mouse event, at its edges too")
    func gripTakesAll() throws {
        let world = World()
        let deck = world.deck()
        deck.show()
        let root = try #require(deck.panel.contentView)
        let xs = [0, 0.5, 3, 6, 16, 335, 664, 667, 669.5, 670], ys = [0, 0.5, 3, 6, 16, 90, 164, 177, 179.5, 180]
        for x in xs {
            for y in ys {
                let hit = root.hitTest(CGPoint(x: x, y: y))
                #expect(hit !== deck.host.view, "the page took \(x),\(y)")
                // AppKit gives a view the points of its frame past its bottom edge and up to its top edge.
                if x < 670, y > 0 { #expect(hit === deck.panel.grip, "at \(x),\(y)") }
            }
        }
        world.end()
    }

    /// A press at a point of each zone, in the Deck's own space, and the frame after the mouse moves 20 left and 10
    /// down. A move shifts the frame. A resize moves the edges the zone names and keeps the others: the left edge
    /// out to 394, the right in to 1064, the bottom down to 106, the top down to 286.
    nonisolated static let zones: [(Zone, CGPoint, CGRect)] = [
        (.move, CGPoint(x: 335, y: 90), CGRect(x: 394, y: 106, width: 670, height: 180)),
        (.left, CGPoint(x: 3, y: 90), CGRect(x: 394, y: 116, width: 690, height: 180)),
        (.right, CGPoint(x: 667, y: 90), CGRect(x: 414, y: 116, width: 650, height: 180)),
        (.bottom, CGPoint(x: 335, y: 3), CGRect(x: 414, y: 106, width: 670, height: 190)),
        (.top, CGPoint(x: 335, y: 177), CGRect(x: 414, y: 116, width: 670, height: 170)),
        (.bottomLeft, CGPoint(x: 10, y: 10), CGRect(x: 394, y: 106, width: 690, height: 190)),
        (.bottomRight, CGPoint(x: 660, y: 10), CGRect(x: 414, y: 106, width: 650, height: 190)),
        (.topLeft, CGPoint(x: 10, y: 170), CGRect(x: 394, y: 116, width: 690, height: 170)),
        (.topRight, CGPoint(x: 660, y: 170), CGRect(x: 414, y: 116, width: 650, height: 170)),
    ]

    @Test("A press at each zone reaches its rule: the whole Deck moves it, an edge or a corner resizes it", arguments: zones.indices)
    func zone(_ index: Int) {
        let (zone, point, after) = Self.zones[index]
        let world = World()
        let deck = world.deck()
        deck.show()
        let grip = deck.panel.grip
        world.mouse = CGPoint(x: 414 + point.x, y: 116 + point.y)
        grip.mouseDown(with: mouse(.leftMouseDown, at: point))
        #expect(deck.gesture?.zone == zone)
        #expect(deck.follower.rate == .off, "the follower stands still while the owner drags")
        world.mouse.x -= 20
        world.mouse.y -= 10
        grip.mouseDragged(with: mouse(.leftMouseDragged, at: point))
        #expect(deck.frame == after)
        grip.mouseUp(with: mouse(.leftMouseUp, at: point))
        #expect(deck.gesture == nil)
        #expect(deck.follower.rate == .slow)
        world.end()
    }

    @Test("Let go after a move, the place is kept with the size it had; let go after a resize, with the new size")
    func keeps() {
        let world = World()
        let deck = world.deck()
        deck.show()
        let grip = deck.panel.grip
        world.mouse = CGPoint(x: 700, y: 200)
        grip.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 286, y: 84)))
        world.mouse = CGPoint(x: 600, y: 300)
        grip.mouseDragged(with: mouse(.leftMouseDragged, at: CGPoint(x: 286, y: 84)))
        grip.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 286, y: 84)))
        // The frame is 314,216, so its centre is 649, 49 right of the window's 600, and its bottom 116 above it.
        #expect(world.kept == Place(dx: 49, dy: 116, width: 670, height: 180))
        // A fresh Deck reads it, and the window moving 70 right and 50 down takes the Deck with it.
        world.windows = [World.record(CGRect(x: 170, y: 430, width: 1000, height: 600))]
        let again = world.deck()
        again.show()
        #expect(again.frame == CGRect(x: 384, y: 166, width: 670, height: 180))

        world.mouse = CGPoint(x: 1050, y: 300)
        again.panel.grip.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 667, y: 134)))
        world.mouse = CGPoint(x: 1000, y: 300)
        again.panel.grip.mouseDragged(with: mouse(.leftMouseDragged, at: CGPoint(x: 667, y: 134)))
        again.panel.grip.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 667, y: 134)))
        // 620 wide from 384: its centre is 694, and the window's centre is 670.
        #expect(world.kept == Place(dx: 24, dy: 116, width: 620, height: 180))
        world.end()
    }

    @Test("Let go within 14 points of home, the Deck settles home and the memory forgets its place")
    func snapsHome() {
        let world = World()
        let deck = world.deck()
        deck.show()
        let grip = deck.panel.grip
        world.mouse = CGPoint(x: 700, y: 200)
        grip.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 286, y: 84)))
        world.mouse = CGPoint(x: 710, y: 207)
        grip.mouseDragged(with: mouse(.leftMouseDragged, at: CGPoint(x: 286, y: 84)))
        #expect(deck.frame == Self.home.offsetBy(dx: 10, dy: 7))
        grip.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 286, y: 84)))
        #expect(world.kept == nil)
        #expect(deck.frame == Self.home)
        world.end()
    }

    @Test("A double-click sends the Deck home from wherever it was kept")
    func doubleClickHome() {
        let world = World()
        world.preferences.set(Data(#"{"places":{"window":{"dx":-200,"dy":300,"height":200,"width":400}}}"#.utf8), forKey: DeckMemory.key)
        let deck = world.deck()
        deck.show()
        // The centre at 600 - 200, the bottom at 100 + 300.
        #expect(deck.frame == CGRect(x: 200, y: 400, width: 400, height: 200))
        let grip = deck.panel.grip
        world.mouse = CGPoint(x: 400, y: 500)
        grip.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 200, y: 100)))
        grip.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 200, y: 100)))
        grip.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 200, y: 100), clicks: 2))
        grip.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 200, y: 100), clicks: 2))
        #expect(world.kept == nil)
        #expect(deck.frame == Self.home)
        world.end()
    }

    @Test("A resize stops at the smallest size, and the cursor then points outward only")
    func stopsAtSmallest() async throws {
        let world = World()
        let deck = world.deck()
        try await deck.load()
        deck.show()
        deck.offer(try World.cards("cards-3"))
        deck.displayFrame()
        await deck.pushing?.value
        // Three cards: the smallest sizes are 108 by 170 and 308 by 62. Home, 670 by 180, holds both.
        let grip = deck.panel.grip
        world.mouse = CGPoint(x: 1084, y: 200)
        grip.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 668, y: 84)))
        world.mouse = CGPoint(x: 500, y: 200)
        grip.mouseDragged(with: mouse(.leftMouseDragged, at: CGPoint(x: 668, y: 84)))
        // 670 - 584 = 86 wide is past both corners. At 180 tall the corner 108 by 170 holds, so the width stops at 108.
        #expect(deck.frame == CGRect(x: 414, y: 116, width: 108, height: 180))
        #expect(!deck.canShrink(from: .right))
        #expect(deck.canShrink(from: .top))
        world.end()
    }
}
