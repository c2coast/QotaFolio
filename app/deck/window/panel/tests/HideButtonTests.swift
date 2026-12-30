// The hide button on the panel: it shows while the pointer is on the Deck, a press that began on it and is let go on it
// reaches the Deck's holder once, and nothing else does. The Deck is World's, 670 by 180 at home, so the button's square
// is from 651 to 667 across and from 161 to 177 up. Every point is worked out by hand from it.
import AppKit
import DeckHost
@testable import DeckPanel
import DeckWindow
import Foundation
import Testing

@MainActor
@Suite("The Deck's hide button")
struct HideButtonTests {
    static let onButton = CGPoint(x: 659, y: 169), beside = CGPoint(x: 630, y: 169), middle = CGPoint(x: 335, y: 90)

    /// A Deck at home that counts the presses of its button.
    @MainActor
    final class Pressed {
        let world = World()
        let deck: WindowDeck
        var count = 0
        var grip: Grip { deck.panel.grip }

        init() {
            deck = world.deck()
            deck.hidePressed = { [unowned self] in count += 1 }
            deck.show()
        }

        func move(to point: CGPoint) { grip.mouseMoved(with: mouse(.mouseMoved, at: point)) }
        func down(at point: CGPoint, clicks: Int = 1) { grip.mouseDown(with: mouse(.leftMouseDown, at: point, clicks: clicks)) }
        func drag(to point: CGPoint) { grip.mouseDragged(with: mouse(.leftMouseDragged, at: point)) }
        func up(at point: CGPoint) { grip.mouseUp(with: mouse(.leftMouseUp, at: point)) }
        /// The pointer leaves the Deck. The grip reads nothing of the event.
        func leave() { grip.mouseExited(with: mouse(.mouseMoved, at: CGPoint(x: -5, y: 90))) }
    }

    @Test("It shows while the pointer is on the Deck, wherever on it, and goes when the pointer leaves")
    func comesAndGoes() {
        let p = Pressed()
        #expect(p.grip.button.alphaValue == 0)
        p.move(to: Self.middle)
        #expect(p.grip.button.alphaValue == 1)
        #expect(p.grip.button.frame == CGRect(x: 651, y: 161, width: 16, height: 16))
        p.leave()
        #expect(p.grip.button.alphaValue == 0)
        p.world.end()
    }

    @Test("A press let go on it reaches the holder once, and moves nothing")
    func press() {
        let p = Pressed()
        p.move(to: Self.onButton)
        p.down(at: Self.onButton)
        #expect(p.grip.button.isPressed)
        #expect(p.count == 0, "the press is the let-go's")
        #expect(p.deck.gesture == nil)
        p.up(at: CGPoint(x: 653, y: 163))
        #expect(p.count == 1)
        #expect(!p.grip.button.isPressed)
        #expect(p.deck.frame == PanelTests.home)
        #expect(p.world.kept == nil)
        p.world.end()
    }

    @Test("A press that leaves it before the let-go does nothing, and one that comes back to it counts")
    func leaves() {
        let p = Pressed()
        p.move(to: Self.onButton)
        p.down(at: Self.onButton)
        p.drag(to: Self.beside)
        #expect(!p.grip.button.isPressed, "it looks let go")
        p.up(at: Self.beside)
        #expect(p.count == 0)
        #expect(p.deck.frame == PanelTests.home, "the drag moved no Deck")
        p.down(at: Self.onButton)
        p.drag(to: Self.beside)
        p.drag(to: Self.onButton)
        #expect(p.grip.button.isPressed)
        p.up(at: Self.onButton)
        #expect(p.count == 1)
        p.world.end()
    }

    @Test("Let go outside the Deck, the button goes too, since no other event says that the pointer left")
    func letGoOutside() {
        let p = Pressed()
        p.move(to: Self.onButton)
        p.down(at: Self.onButton)
        p.up(at: CGPoint(x: 700, y: 169))
        #expect(p.count == 0)
        #expect(p.grip.button.alphaValue == 0)
        p.world.end()
    }

    @Test("A drag of the Deck that ends on the button is a drag")
    func dragEndsOnIt() {
        let p = Pressed()
        p.move(to: Self.middle)
        p.down(at: Self.middle)
        #expect(p.deck.gesture?.zone == .move)
        p.up(at: Self.onButton)
        #expect(p.count == 0)
        #expect(p.deck.gesture == nil)
        p.world.end()
    }

    @Test("A quick second click on it is a press of it, and not the double-click that sends the Deck home")
    func secondClick() {
        let p = Pressed()
        p.world.preferences.set(Data(#"{"places":{"window":{"dx":-200,"dy":300,"height":180,"width":670}}}"#.utf8), forKey: DeckMemory.key)
        p.deck.place()
        p.move(to: Self.onButton)
        p.down(at: Self.onButton, clicks: 2)
        p.up(at: Self.onButton)
        #expect(p.count == 1)
        #expect(p.world.kept == Place(dx: -200, dy: 300, width: 670, height: 180))
        p.world.end()
    }

    @Test("A Deck that came up under a still pointer shows no button, and a click where it would be hides nothing")
    func stillPointer() {
        let p = Pressed()
        p.down(at: Self.onButton)
        #expect(p.deck.gesture?.zone == .topRight)
        p.up(at: Self.onButton)
        #expect(p.count == 0)
        // The Deck goes out with its window while the pointer is on it, and comes back with the pointer elsewhere.
        p.move(to: Self.onButton)
        let windows = p.world.windows
        p.world.windows = []
        p.deck.tick()
        #expect(p.deck.order == .out)
        p.world.windows = windows
        p.deck.tick()
        #expect(p.deck.order == .at(.floating))
        #expect(p.grip.button.alphaValue == 0)
        p.world.end()
    }

    @Test("A Deck that nothing can hide has no button, and its top right corner resizes both edges")
    func none() {
        let p = Pressed()
        p.deck.hidePressed = nil
        p.move(to: Self.onButton)
        #expect(p.grip.button.isHidden)
        p.down(at: Self.onButton)
        #expect(p.deck.gesture?.zone == .topRight)
        p.up(at: Self.onButton)
        #expect(p.count == 0)
        p.world.end()
    }

    @Test("While it shows, a press between it and an edge of the Deck resizes that edge alone")
    func besideIt() {
        let p = Pressed()
        p.move(to: Self.middle)
        // 1 from the right edge and 11 from the top, and then the other way round.
        for (point, zone) in [(CGPoint(x: 669, y: 169), Zone.right), (CGPoint(x: 659, y: 179), .top)] {
            p.down(at: point)
            #expect(p.deck.gesture?.zone == zone)
            p.up(at: point)
        }
        #expect(p.count == 0)
        p.world.end()
    }

    @Test("It keeps its place from the top right as the Deck is resized, and a Deck too small for it has none")
    func resized() {
        let p = Pressed()
        p.deck.panel.setContentSize(CGSize(width: 308, height: 62))
        #expect(p.grip.button.frame == CGRect(x: 289, y: 43, width: 16, height: 16))
        p.deck.panel.setContentSize(CGSize(width: 308, height: 34))
        #expect(p.grip.button.isHidden)
        p.deck.panel.setContentSize(CGSize(width: 108, height: 170))
        #expect(!p.grip.button.isHidden)
        #expect(p.grip.button.frame == CGRect(x: 89, y: 151, width: 16, height: 16))
        p.world.end()
    }

    @Test("The arrow is its cursor, and its tooltip and VoiceOver say what it does and how the Deck comes back")
    func says() {
        let p = Pressed()
        #expect(p.grip.cursor(for: .hide) == .arrow)
        let words = "Hide the Deck for this session. Type /deck there to bring it back."
        #expect(p.grip.view(p.grip, stringForToolTip: 0, point: Self.onButton, userData: nil) == words)
        #expect(p.deck.panel.allowsToolTipsWhenApplicationIsInactive)
        let button = p.grip.button
        #expect(button.isAccessibilityElement())
        #expect(button.accessibilityRole() == .button)
        #expect(button.accessibilityLabel() == words)
        // With no pointer on the Deck, VoiceOver's press still reaches the holder.
        #expect(button.accessibilityPerformPress())
        #expect(p.count == 1)
        p.world.end()
    }

    @Test("The panel draws it in its zone's square and nothing else over the page", arguments: [Look(.light), Look(.dark)])
    func drawn(_ look: Look) throws {
        let picture = NSBitmapImageRep(cgImage: try #require(Panel.overPage(size: CGSize(width: 308, height: 62), look: look)))
        #expect(picture.pixelsWide == 616 && picture.pixelsHigh == 124)
        // Two pixels to the point, from the top: the square is 578 to 610 across and 6 to 38 down.
        var across = Set<Int>(), down = Set<Int>()
        for x in 0..<616 {
            for y in 0..<124 where (picture.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 {
                across.insert(x)
                down.insert(y)
            }
        }
        #expect(across.min() == 578 && across.max() == 609)
        #expect(down.min() == 6 && down.max() == 37)
        // Inside the disc and off the cross, 3 points from its left: solid grey, 0x76 of 0xFF.
        let disc = try #require(picture.colorAt(x: 584, y: 22))
        #expect(disc.alphaComponent == 1)
        #expect(abs(disc.redComponent - 0.463) < 0.01)
        // The cross's middle is white.
        let cross = try #require(picture.colorAt(x: 594, y: 22))
        #expect(cross.redComponent > 0.95)
    }
}
