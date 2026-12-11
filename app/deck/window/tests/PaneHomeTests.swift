import CoreGraphics
import ITerm2
@testable import DeckWindow
import Testing

/// The geometry is the owner's, measured: the window at (31,144), 1864 by 932, and the pane's text area at (31,214),
/// 1864 by 862. A cell is 9 by 20, and the first is at (36,214), so a row is 20 points tall and the grid starts 5 points
/// in. 862 / 20 is 43 rows, with 2 points to spare at the pane's foot, and 1864 / 9 is 207 columns, of which the grid
/// holds 206. The window list has its origin at the top left and the frames of the rules at the bottom left, so every
/// value below is turned once, as `primaryHeight - y - height`. The primary screen is 1200 points tall in the owner's
/// case, and 1300 in the cases of a taller grid, so that the pane lies on it. The screen's visible frame is 23 points
/// short of it, for the menu bar, and 1920 wide.
@Suite("Home over a pane's rows")
struct PaneHomeTests {
    static let ownerPane = Pane(bounds: CGRect(x: 31, y: 214, width: 1864, height: 862),
                                firstCell: CGRect(x: 36, y: 214, width: 9, height: 20),
                                lines: Screen.lines("agents-3-w206-h43"))

    static func screen(_ primary: Double) -> CGRect { CGRect(x: 0, y: 0, width: 1920, height: primary - 23) }

    static func around(_ smallest: Smallest, primary: Double = 1200) -> Surroundings {
        Surroundings(window: .zero, screen: screen(primary), smallest: smallest)
    }

    /// A pane of the owner's cells at his pane's origin, as large as a fixture's grid: 5 points and 9 for each column
    /// wide, and 20 for each row and 2 more tall.
    static func pane(_ name: String, columns: Int) -> Pane {
        let lines = Screen.lines(name)
        return Pane(bounds: CGRect(x: 31, y: 214, width: Double(5 + 9 * columns), height: Double(20 * lines.count + 2)),
                    firstCell: CGRect(x: 36, y: 214, width: 9, height: 20), lines: lines)
    }

    static func frame(_ pane: Pane, _ smallest: Smallest, primary: Double = 1200) -> CGRect {
        Home.frame(of: pane, rows: AgentRows.find(in: pane.lines), primaryHeight: primary, in: around(smallest, primary: primary))
    }

    @Test("The pane's bounds are turned once: its bottom is the primary screen's height less the pane's bottom")
    func flip() {
        // 1200 - 214 - 862 = 124.
        #expect(Self.ownerPane.cocoaBounds(primaryHeight: 1200) == CGRect(x: 31, y: 124, width: 1864, height: 862))
    }

    @Test("Home is over the times: right on the pane's right, bottom on the last row's bottom, top on the main row's top")
    func ownerHome() {
        // Rows: main on line 39, last on 42, rule on 36, names end at 59. In the window list a line k starts at
        // y 214 + 20k: the main row at 994, the last row's bottom at 214 + 20 * 43 = 1074, the rule's at 214 + 20 * 37 = 954.
        // Flipped for 1200: 206, 126 and 246. The right edge is 31 + 1864 = 1895. The left is 36 + 9 * (59 + 2) = 585, so
        // the room is 1310 by 80 and the rule allows 120. A smallest size of 300 by 100 needs 100: the Deck is 100 tall.
        #expect(Self.frame(Self.ownerPane, Smallest(CGSize(width: 300, height: 100))) == CGRect(x: 585, y: 126, width: 1310, height: 100))
    }

    @Test("When the cards need no more than the rows' height, the Deck is exactly the rows")
    func exactlyTheRows() {
        // 300 by 60 is inside the room of 1310 by 80: top 126 + 80 = 206, the main row's top.
        #expect(Self.frame(Self.ownerPane, Smallest(CGSize(width: 300, height: 60))) == CGRect(x: 585, y: 126, width: 1310, height: 80))
    }

    @Test("Of a staircase, home takes the corner with the least height among those that the room's width holds")
    func staircase() {
        // 300 by 110, 700 by 90 and 1500 by 50: the room is 1310 wide, so 700 by 90 is the last that fits, and 90 is no more than 120.
        let smallest = Smallest(CGSize(width: 300, height: 110), [CGSize(width: 700, height: 90), CGSize(width: 1500, height: 50)])
        #expect(Self.frame(Self.ownerPane, smallest) == CGRect(x: 585, y: 126, width: 1310, height: 90))
    }

    @Test("When the cards are too wide for the room, and one corner is short enough, the Deck grows left over the names")
    func growsLeftOverTheNames() {
        // Only 1400 by 100 is allowed. The room is 1310. The Deck is 1400 wide: its left is 1895 - 1400 = 495, which is
        // left of the names' end at 36 + 9 * 59 = 567. The rule still lies above its top: 126 + 100 = 226 <= 246.
        #expect(Self.frame(Self.ownerPane, Smallest(CGSize(width: 1400, height: 100))) == CGRect(x: 495, y: 126, width: 1400, height: 100))
    }

    @Test("When no allowed size is short enough, the cards win and the Deck covers the rule")
    func coversTheRule() {
        // 400 by 300 and 1500 by 200 are both taller than the 120 the rule allows. The widest, 1500 by 200, is taken: left
        // 1895 - 1500 = 395, and its top 126 + 200 = 326 is past the rule's bottom at 246.
        let smallest = Smallest(CGSize(width: 400, height: 300), [CGSize(width: 1500, height: 200)])
        #expect(Self.frame(Self.ownerPane, smallest) == CGRect(x: 395, y: 126, width: 1500, height: 200))
    }

    @Test("The frame is kept on the screen")
    func keptOnScreen() {
        // The Deck is 1500 by 100 and its bottom is 126. On a screen 1000 wide and 190 tall it is cut to 1000 wide.
        let around = Surroundings(window: .zero, screen: CGRect(x: 0, y: 0, width: 1000, height: 190), smallest: Smallest(CGSize(width: 1500, height: 100)))
        let frame = Home.frame(of: Self.ownerPane, rows: AgentRows.find(in: Self.ownerPane.lines), primaryHeight: 1200, in: around)
        // Width 1500 is cut to 1000, with x at 0. The bottom 126 and the height 100 would end at 226, past 190, so y is 190 - 100 = 90.
        #expect(frame == CGRect(x: 0, y: 90, width: 1000, height: 100))
    }

    @Test("In a narrow pane the room right of the names is too small for the cards, and the Deck grows left over the names")
    func narrowPane() {
        // 80 columns by 24 rows: the pane's right is 31 + 5 + 9 * 80 = 756. Rows: main on 20, last on 23, rule on 17, and
        // the longest name, cut to fit, ends at 56. The room's left is 36 + 9 * 58 = 558, so it is 198 wide. In the window list
        // the last row's bottom is 214 + 20 * 24 = 694, flipped for 1200: 506. The main row's top is 214 + 20 * 20 = 614,
        // flipped 586, so the rows are 80 tall; the rule's bottom is 214 + 20 * 18 = 574, flipped 626, which allows 120.
        // Only 300 by 100 is allowed, wider than 198: the Deck is 300 wide, with its left at 756 - 300 = 456, over the names,
        // which end at 36 + 9 * 56 = 540.
        let frame = Self.frame(Self.pane("agents-3-w80", columns: 80), Smallest(CGSize(width: 300, height: 100)))
        #expect(frame == CGRect(x: 456, y: 506, width: 300, height: 100))
    }

    @Test("More agents make more rows, and home grows upward with them while its bottom stays")
    func growsWithAgents() {
        // 160 columns: the pane's right is 31 + 5 + 9 * 160 = 1476. The grid has 50 rows: the last line's bottom is at
        // 214 + 20 * 50 = 1214, flipped for 1300 it is 86. With a smallest size of 300 by 60:
        let smallest = Smallest(CGSize(width: 300, height: 60))
        // One agent: main on 48, names end at 41, left 36 + 9 * 43 = 423, width 1476 - 423 = 1053. Main's top is 214 + 20 * 48 = 1174, flipped 126, so 126 - 86 = 40 tall. 60 is taller, and the rule's bottom is 214 + 20 * 46 = 1134, flipped 166: 80 allowed.
        #expect(Self.frame(Self.pane("agents-1-w160", columns: 160), smallest, primary: 1300) == CGRect(x: 423, y: 86, width: 1053, height: 60))
        // Three agents: main on 46 (top flipped 166), so 80 tall. Names end at 59, left 36 + 9 * 61 = 585, width 891.
        #expect(Self.frame(Self.pane("agents-3-w160", columns: 160), smallest, primary: 1300) == CGRect(x: 585, y: 86, width: 891, height: 80))
        // Six agents: main on 43 (top 1300 - 214 - 860 = 226), so 140 tall. Names end at 48, left 36 + 9 * 50 = 486, width 990.
        #expect(Self.frame(Self.pane("agents-6-w160", columns: 160), smallest, primary: 1300) == CGRect(x: 486, y: 86, width: 990, height: 140))
    }

    @Test("With a pane and no rows, home is the pane's bottom right")
    func noRows() {
        // Home's share is 0.67 of 1864: 1248.88. Its right is 16 in from 1895, so its left is 630.12, and its bottom is 16 up from the pane's 124.
        let frame = Home.frame(of: Self.ownerPane, rows: nil, primaryHeight: 1200, in: Self.around(Smallest(CGSize(width: 300, height: 100))))
        #expect(abs(frame.minX - 630.12) < 1e-6 && abs(frame.width - 1248.88) < 1e-6)
        #expect(frame.minY == 140 && frame.height == 180)
    }

    @Test("A place given against the pane is the offset from its bottom centre, and the Deck keeps it when the pane moves")
    func placeAgainstPane() {
        let pane = Self.ownerPane.cocoaBounds(primaryHeight: 1200)
        let frame = CGRect(x: 585, y: 126, width: 1310, height: 100)
        // The pane's centre is at x 31 + 932 = 963, the Deck's at 585 + 655 = 1240: dx 277. The bottoms are 124 and 126: dy 2.
        let place = Place(frame: frame, in: pane)
        #expect(place == PlaceTests.place(277, 2, 1310, 100))
        let around = Surroundings(window: pane, screen: Self.screen(1200), smallest: Smallest(CGSize(width: 300, height: 100)))
        #expect(place?.frame(in: around) == frame)
        // The pane moves 20 left and 50 down: its rectangle is (11, 74), so the Deck's x is 11 + 932 + 277 - 655 = 565, and y 74 + 2 = 76.
        let moved = Surroundings(window: pane.offsetBy(dx: -20, dy: -50), screen: Self.screen(1200), smallest: around.smallest)
        #expect(place?.frame(in: moved) == CGRect(x: 565, y: 76, width: 1310, height: 100))
    }

    @Test("A Deck dropped within the snap of a pane's home settles there, and one dropped further does not")
    func snapsToPaneHome() {
        let home = CGRect(x: 585, y: 126, width: 1310, height: 100)
        #expect(Home.snaps(home, home: home))
        #expect(Home.snaps(home.offsetBy(dx: 10, dy: -10), home: home))
        #expect(!Home.snaps(home.offsetBy(dx: 14, dy: 0), home: home))
        #expect(!Home.snaps(CGRect(x: 585, y: 126, width: 1310, height: 120), home: home))
    }
}
