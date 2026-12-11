import CoreGraphics
import ITerm2
@testable import DeckWindow
import Testing

/// What a Deck lies on. The pane's geometry is the owner's, as in `PaneHomeTests`: the window at (31,144), 1864 by
/// 932, the pane at (31,214), 1864 by 862, and the first cell at (36,214), 9 by 20, on a primary screen 1200 tall.
@Suite("What a Deck lies on")
struct AnchorTests {
    static let window = CGRect(x: 31, y: 144, width: 1864, height: 932)
    static let pane = PaneHomeTests.ownerPane
    static let screen = PaneHomeTests.screen(1200)
    static let smallest = Smallest(CGSize(width: 300, height: 100))

    @Test("A Deck over its window keeps its place against the window, and is at the window's home without one")
    func window() {
        let frame = CGRect(x: 100, y: 100, width: 1000, height: 600)
        let anchor = Anchor.window(frame)
        #expect(anchor.reference == .window)
        #expect(anchor.rect == frame)
        // PlaceTests' window: home is 670 by 180 at 414,116.
        #expect(anchor.home(screen: PlaceTests.screen, smallest: PlaceTests.small) == CGRect(x: 414, y: 116, width: 670, height: 180))
        #expect(anchor.homePlace(screen: PlaceTests.screen) == PlaceTests.place(149, 16, 670, 180))
        #expect(anchor.frame(PlaceTests.place(50, 20, 400, 120), screen: PlaceTests.screen, smallest: PlaceTests.small)
            == CGRect(x: 450, y: 120, width: 400, height: 120))
    }

    @Test("A Deck on a pane is at home over the rows, and keeps a place against the pane under the pane's kind")
    func pane() {
        let anchor = PaneReading(pane: Self.pane, window: Self.window).anchor(window: Self.window, primaryHeight: 1200)
        #expect(anchor.reference == .pane)
        #expect(anchor.rect == CGRect(x: 31, y: 124, width: 1864, height: 862))
        // PaneHomeTests.ownerHome: 1310 by 100 at 585,126.
        let home = CGRect(x: 585, y: 126, width: 1310, height: 100)
        #expect(anchor.home(screen: Self.screen, smallest: Self.smallest) == home)
        // Before the cards grow it, home is the rows' room, 1310 by 80 at 585,126. Its centre is 1240, the pane's 963:
        // dx 277. Its bottom is 2 above the pane's 124.
        #expect(anchor.homePlace(screen: Self.screen) == PlaceTests.place(277, 2, 1310, 80))
        #expect(anchor.frame(nil, screen: Self.screen, smallest: Self.smallest) == home)
        // A place 100 left of the pane's centre and 300 up: x 963 - 100 - 200 = 663, y 124 + 300 = 424.
        #expect(anchor.frame(PlaceTests.place(-100, 300, 400, 150), screen: Self.screen, smallest: Self.smallest)
            == CGRect(x: 663, y: 424, width: 400, height: 150))
    }

    @Test("Between reads the pane follows its window: a move exactly, a resize at its edges, with the grid at its foot")
    func following() {
        let reading = PaneReading(pane: Self.pane, window: Self.window)
        #expect(reading.rows == AgentRows.find(in: Self.pane.lines))
        // The window moves 100 right and 50 down in the window list: so do the pane and its first cell.
        let moved = reading.following(Self.window.offsetBy(dx: 100, dy: 50))
        #expect(moved.bounds == CGRect(x: 131, y: 264, width: 1864, height: 862))
        #expect(moved.firstCell == CGRect(x: 136, y: 264, width: 9, height: 20))
        #expect(moved.lines == Self.pane.lines)
        // Its top edge goes 30 up, so the window is 962 tall and its foot stays at 1076. The pane keeps its 70 below the
        // window's top, so it starts at 184 and is 892 tall; its foot stays, and so does the grid.
        let taller = reading.following(CGRect(x: 31, y: 114, width: 1864, height: 962))
        #expect(taller.bounds == CGRect(x: 31, y: 184, width: 1864, height: 892))
        #expect(taller.firstCell == CGRect(x: 36, y: 214, width: 9, height: 20))
        // Its right edge goes 100 out: the pane is 1964 wide, and the grid stays at the left.
        let wider = reading.following(CGRect(x: 31, y: 144, width: 1964, height: 932))
        #expect(wider.bounds == CGRect(x: 31, y: 214, width: 1964, height: 862))
        #expect(wider.firstCell == Self.pane.firstCell)
        // Home moves with the window: 20 left, and 50 down in the window list is 50 down on the screen.
        let home = reading.anchor(window: Self.window.offsetBy(dx: -20, dy: 50), primaryHeight: 1200).home(screen: Self.screen, smallest: Self.smallest)
        #expect(home == CGRect(x: 565, y: 76, width: 1310, height: 100))
    }
}
