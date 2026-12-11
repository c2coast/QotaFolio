import CoreGraphics
import Foundation
@testable import ITerm2
import Testing

/// The rules on lists written by hand. The sizes are those of a list this Mac gave, which held one real window of
/// 1864 by 932, four strips of 1920 by 30, a helper of 297 by 62 on layer 103 at alpha 0.1 and one of 500 by 500 off
/// screen; the positions are made up. The primary screen is 1080 points tall. `bounds` run from the top left.
@Suite("iTerm2's windows")
struct WindowListTests {
    static let iterm: pid_t = 500
    static let safari: pid_t = 600
    static let primaryHeight = 1080.0

    static func record(_ number: UInt32, owner: pid_t = iterm, layer: Int = 0, _ bounds: CGRect, alpha: Double = 1,
                       onScreen: Bool = true, order: Int) -> WindowRecord {
        WindowRecord(number: WindowNumber(number), owner: owner, layer: layer, bounds: bounds, alpha: alpha, isOnScreen: onScreen, order: order)
    }

    /// iTerm2's one real window, with the strips and helpers it owns around it, and a browser in front of it.
    static var thisMac: [WindowRecord] {
        [
            record(1, owner: safari, CGRect(x: 400, y: 200, width: 900, height: 700), order: 0),
            record(101, CGRect(x: 28, y: 24, width: 1864, height: 932), order: 1),
            record(102, CGRect(x: 0, y: 0, width: 1920, height: 30), onScreen: false, order: 9),
            record(103, CGRect(x: 0, y: 30, width: 1920, height: 30), onScreen: false, order: 9),
            record(104, CGRect(x: 0, y: 60, width: 1920, height: 30), onScreen: false, order: 9),
            record(105, CGRect(x: 0, y: 90, width: 1920, height: 30), onScreen: false, order: 9),
            record(106, layer: 103, CGRect(x: 800, y: 500, width: 297, height: 62), alpha: 0.1, order: 9),
            record(107, CGRect(x: 100, y: 100, width: 500, height: 500), onScreen: false, order: 9),
        ]
    }

    @Test("The front window is the one real window, among strips, a helper on a high layer and another app's window")
    func chooseOne() {
        #expect(WindowList(Self.thisMac, owner: Self.iterm).front?.number == WindowNumber(101))
    }

    @Test("It does not depend on the order of the array")
    func arrayOrder() {
        #expect(WindowList(Self.thisMac.reversed(), owner: Self.iterm).front?.number == WindowNumber(101))
    }

    @Test("Of two windows the one with the smaller order is in front")
    func twoWindows() {
        let second = Self.record(201, CGRect(x: 600, y: 300, width: 1000, height: 600), order: 0)
        let back = Self.record(202, CGRect(x: 100, y: 100, width: 1000, height: 600), order: 4)
        #expect(WindowList(Self.thisMac + [back, second], owner: Self.iterm).front?.number == WindowNumber(201))
        #expect(WindowList(Self.thisMac + [back], owner: Self.iterm).front?.number == WindowNumber(101))
    }

    @Test("A minimized window is not in front, and the window behind it is")
    func minimized() {
        let hidden = Self.record(201, CGRect(x: 600, y: 300, width: 1000, height: 600), onScreen: false, order: 0)
        #expect(WindowList(Self.thisMac + [hidden], owner: Self.iterm).front?.number == WindowNumber(101))
        #expect(!WindowList(Self.thisMac + [hidden], owner: Self.iterm).isOnScreen(WindowNumber(201)))
    }

    @Test("A window on a higher layer, a window that is not seen and a small one are not terminal windows")
    func notTerminals() {
        let list = [
            Self.record(301, layer: 103, CGRect(x: 0, y: 0, width: 800, height: 600), order: 0),
            Self.record(302, CGRect(x: 0, y: 0, width: 800, height: 600), alpha: 0, order: 1),
            Self.record(303, CGRect(x: 0, y: 0, width: 199, height: 300), order: 2),
            Self.record(304, CGRect(x: 0, y: 0, width: 300, height: 99), order: 3),
        ]
        #expect(WindowList(list, owner: Self.iterm).front == nil)
        #expect(WindowList(list + [Self.record(305, CGRect(x: 0, y: 0, width: 200, height: 100), order: 4)], owner: Self.iterm).front?.number == WindowNumber(305))
    }

    @Test("A window of another app is not iTerm2's")
    func otherOwner() {
        #expect(WindowList(Self.thisMac, owner: Self.safari).front?.number == WindowNumber(1))
        #expect(WindowList(Self.thisMac, owner: 999).front == nil)
    }

    @Test("A window is on screen when its record says so, and a window with no record is not")
    func onScreen() {
        let list = WindowList(Self.thisMac, owner: Self.iterm)
        #expect(list.isOnScreen(WindowNumber(101)))
        #expect(!list.isOnScreen(WindowNumber(102)))
        #expect(!list.isOnScreen(WindowNumber(999)))
    }

    @Test("Bounds from the top left are a frame from the bottom left")
    func flip() {
        let frame = Self.thisMac[1].cocoaFrame(primaryHeight: Self.primaryHeight)
        #expect(frame == CGRect(x: 28, y: 124, width: 1864, height: 932))
    }

    // The Deck at the bottom of window 101: a frame from x 700, y 134, 500 wide and 120 tall, with the bottom at 134.
    static let deck = CGRect(x: 700, y: 134, width: 500, height: 120)

    @Test("Another iTerm2 window in front of the Deck's window, over the Deck's frame, covers it")
    func covered() {
        // Bounds 1000,600 and 800 by 400 are the frame 1000,80, 800 by 400: it overlaps the Deck in x 1000 to 1200.
        let front = Self.record(201, CGRect(x: 1000, y: 600, width: 800, height: 400), order: 0)
        let list = WindowList(Self.thisMac + [front], owner: Self.iterm)
        #expect(list.covers(Self.deck, above: WindowNumber(101), primaryHeight: Self.primaryHeight))
    }

    @Test("A window behind the Deck's window, one beside the Deck and one that only touches it cover nothing")
    func notCovered() {
        let behind = Self.record(201, CGRect(x: 1000, y: 600, width: 800, height: 400), order: 5)
        #expect(!WindowList(Self.thisMac + [behind], owner: Self.iterm).covers(Self.deck, above: WindowNumber(101), primaryHeight: Self.primaryHeight))
        // Frame 1300,80, 500 by 400: it starts where the Deck's frame ends in x, 1200 to 1300 is clear.
        let beside = Self.record(202, CGRect(x: 1300, y: 600, width: 500, height: 400), order: 0)
        #expect(!WindowList(Self.thisMac + [beside], owner: Self.iterm).covers(Self.deck, above: WindowNumber(101), primaryHeight: Self.primaryHeight))
        // Frame 1200,134, 500 by 400: its left edge is the Deck's right edge.
        let touching = Self.record(203, CGRect(x: 1200, y: 546, width: 500, height: 400), order: 0)
        #expect(!WindowList(Self.thisMac + [touching], owner: Self.iterm).covers(Self.deck, above: WindowNumber(101), primaryHeight: Self.primaryHeight))
    }

    @Test("Another app's window in front, a helper in front and the Deck's own window cover nothing, and a window with no record is covered by nothing")
    func notCoveredByOthers() {
        // The browser, record 1, is in front of window 101 and over the Deck, but it is not iTerm2's.
        let list = WindowList(Self.thisMac, owner: Self.iterm)
        #expect(!list.covers(Self.deck, above: WindowNumber(101), primaryHeight: Self.primaryHeight))
        #expect(!list.covers(Self.deck, above: WindowNumber(999), primaryHeight: Self.primaryHeight))
    }
}
