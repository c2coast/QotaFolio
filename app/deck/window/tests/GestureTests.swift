import CoreGraphics
@testable import DeckWindow
import Testing

@Suite("A press and a drag on the Deck")
struct GestureTests {
    /// A Deck of 400 by 200 in its own space, with no hide button showing. HideZoneTests holds the zones with one.
    static let size = CGSize(width: 400, height: 200)

    @Test("The whole Deck moves it, an edge band of 6 resizes that edge, and a corner square of 16 resizes both")
    func zones() {
        let at = { (x: Double, y: Double) in Zone.at(CGPoint(x: x, y: y), in: Self.size, hideShows: false) }
        #expect(at(200, 100) == .move)
        #expect(at(3, 100) == .left)
        #expect(at(397, 100) == .right)
        #expect(at(200, 4) == .bottom)
        #expect(at(200, 196) == .top)
        #expect(at(10, 10) == .bottomLeft)
        #expect(at(390, 10) == .bottomRight)
        #expect(at(10, 190) == .topLeft)
        #expect(at(390, 190) == .topRight)
        #expect(at(3, 3) == .bottomLeft)
        #expect(at(0, 0) == .bottomLeft)
        #expect(at(400, 200) == .topRight)
    }

    @Test("A band is 6 points and a corner is 16, and the point at the limit is outside both")
    func limits() {
        let at = { (x: Double, y: Double) in Zone.at(CGPoint(x: x, y: y), in: Self.size, hideShows: false) }
        #expect(at(5.9, 100) == .left)
        #expect(at(6, 100) == .move)
        #expect(at(394.1, 100) == .right)
        #expect(at(394, 100) == .move)
        #expect(at(200, 5.9) == .bottom)
        #expect(at(200, 6) == .move)
        #expect(at(15.9, 15.9) == .bottomLeft)
        #expect(at(16, 16) == .move)
        // Within 16 of the left edge, but 100 from either horizontal edge: past the band of 6, so it moves.
        #expect(at(15.9, 100) == .move)
        // Within 16 of the left edge and within 16 of the bottom edge, 10 and 15: a corner, though neither is in a band.
        #expect(at(10, 15) == .bottomLeft)
    }

    @Test("A point outside the Deck is in no zone")
    func outside() {
        #expect(Zone.at(CGPoint(x: -1, y: 100), in: Self.size, hideShows: true) == nil)
        #expect(Zone.at(CGPoint(x: 200, y: 201), in: Self.size, hideShows: true) == nil)
    }

    @Test("Each zone says which edges it pulls")
    func sides() {
        let pulls = Zone.allCases.map { "\($0.xSide),\($0.ySide)" }
        #expect(pulls == ["0,0", "0,0", "-1,0", "1,0", "0,-1", "0,1", "-1,-1", "1,-1", "-1,1", "1,1"])
    }

    // The Deck's frame at the grab, and the mouse at 500,300, on a Smallest that is no obstacle.
    static let start = CGRect(x: 100, y: 100, width: 400, height: 200)
    static let grab = CGPoint(x: 500, y: 300)
    static let free = Smallest(CGSize(width: 10, height: 10))

    static func frame(_ zone: Zone, dx: Double, dy: Double, smallest: Smallest = free) -> CGRect {
        Gesture(zone: zone, mouse: grab, start: start).frame(mouse: CGPoint(x: grab.x + dx, y: grab.y + dy), smallest: smallest)
    }

    @Test("A move tracks the mouse one to one, as far as the mouse goes")
    func move() {
        #expect(Self.frame(.move, dx: 30, dy: -40) == CGRect(x: 130, y: 60, width: 400, height: 200))
        #expect(Self.frame(.move, dx: -700.5, dy: 1000.25) == CGRect(x: -600.5, y: 1100.25, width: 400, height: 200))
        #expect(Self.frame(.move, dx: 0, dy: 0) == Self.start)
    }

    @Test("An edge moves that edge and keeps the one across from it")
    func edges() {
        #expect(Self.frame(.right, dx: 60, dy: 25) == CGRect(x: 100, y: 100, width: 460, height: 200))
        #expect(Self.frame(.left, dx: -50, dy: 25) == CGRect(x: 50, y: 100, width: 450, height: 200))
        #expect(Self.frame(.top, dx: 25, dy: 30) == CGRect(x: 100, y: 100, width: 400, height: 230))
        // The bottom edge pulled down by 40: the height is 240 and the top stays at 300.
        #expect(Self.frame(.bottom, dx: 25, dy: -40) == CGRect(x: 100, y: 60, width: 400, height: 240))
    }

    @Test("A corner moves both its edges")
    func corners() {
        #expect(Self.frame(.topRight, dx: 20, dy: -10) == CGRect(x: 100, y: 100, width: 420, height: 190))
        #expect(Self.frame(.bottomLeft, dx: 30, dy: -20) == CGRect(x: 130, y: 80, width: 370, height: 220))
        #expect(Self.frame(.topLeft, dx: -10, dy: 15) == CGRect(x: 90, y: 100, width: 410, height: 215))
        #expect(Self.frame(.bottomRight, dx: 15, dy: 50) == CGRect(x: 100, y: 150, width: 415, height: 150))
    }

    @Test("A resize stops hard at the smallest size, and its far edges stay")
    func atTheSmallest() {
        let one = Smallest(CGSize(width: 300, height: 150))
        // The right edge pulled in by 250 would be 150 wide: 300.
        #expect(Self.frame(.right, dx: -250, dy: 0, smallest: one) == CGRect(x: 100, y: 100, width: 300, height: 200))
        // The left edge pushed in by 250: 300 wide, and the right edge stays at 500, so the left is at 200.
        #expect(Self.frame(.left, dx: 250, dy: 0, smallest: one) == CGRect(x: 200, y: 100, width: 300, height: 200))
        // The bottom edge pushed up by 100: 100 tall would go to 150, and the top stays at 300.
        #expect(Self.frame(.bottom, dx: 0, dy: 100, smallest: one) == CGRect(x: 100, y: 150, width: 400, height: 150))
        // A corner, both axes: 150 by 100 goes to 300 by 150 about the far corner.
        #expect(Self.frame(.topLeft, dx: 250, dy: -100, smallest: one) == CGRect(x: 200, y: 100, width: 300, height: 150))
        // A size that is allowed is not touched, so the smallest is not a floor under a size above it.
        #expect(Self.frame(.right, dx: -100, dy: 0, smallest: one) == CGRect(x: 100, y: 100, width: 300, height: 200))
    }

    @Test("A resize at a step of the staircase stops at the step for the height it keeps")
    func atAStep() {
        // 200 by 150, 400 by 80 and 100 by 300. At height 200 the width stops at 200: the corner 200 by 150 holds it.
        let steps = SmallestTests.steps
        #expect(Self.frame(.right, dx: -300, dy: 0, smallest: steps) == CGRect(x: 100, y: 100, width: 200, height: 200))
    }

    // The window and the screen of PlaceTests, and the Deck at the owner's place 50,20, 400 by 120.
    static let around = PlaceTests.around()
    static let home = PlaceTests.home(around)
    static let current = PlaceTests.place(50, 20, 400, 120)

    @Test("Letting go at home gives no place, and the memory forgets its place")
    func letGoAtHome() {
        let gesture = Gesture(zone: .move, mouse: Self.grab, start: Self.start)
        #expect(gesture.place(letGoAt: CGRect(x: 418, y: 120, width: 664, height: 185), in: Self.around, home: Self.home, current: Self.current) == nil)
    }

    @Test("Letting go after a move gives the place of the frame, with the size the Deck had")
    func letGoAfterMove() {
        let gesture = Gesture(zone: .move, mouse: Self.grab, start: Self.start)
        let place = gesture.place(letGoAt: CGRect(x: 520, y: 200, width: 250, height: 150), in: Self.around, home: Self.home, current: Self.current)
        // The frame was grown to 250 by 150 for its cards. Its centre is 645 and the window's is 600; its bottom is 100 above.
        #expect(place == PlaceTests.place(45, 100, 400, 120))
    }

    @Test("A drop near a pane's home settles there and keeps nothing; a drop at the window's home is a place on the pane")
    func letGoOnAPane() {
        // The owner's pane and its home, 1310 by 100 at 585,126, as in AnchorTests.
        let pane = CGRect(x: 31, y: 124, width: 1864, height: 862)
        let around = Surroundings(window: pane, screen: AnchorTests.screen, smallest: AnchorTests.smallest)
        let home = CGRect(x: 585, y: 126, width: 1310, height: 100)
        let current = PlaceTests.place(277, 2, 1310, 100)
        let gesture = Gesture(zone: .move, mouse: Self.grab, start: home)
        #expect(gesture.place(letGoAt: home.offsetBy(dx: -10, dy: 12), in: around, home: home, current: current) == nil)
        // Let go at the bottom right that a pane with no rows has, 1248.88 wide at 630.12 and 16 up: its centre is
        // 1254.56, 14.56 from home's, so it is a place, 291.56 right of the pane's centre at 963, with the size it had.
        let corner = CGRect(x: 630.12, y: 140, width: 1248.88, height: 180)
        let place = gesture.place(letGoAt: corner, in: around, home: home, current: current)
        #expect(place.map { abs($0.dx - 291.56) < 1e-6 && $0.dy == 16 && $0.width == 1310 && $0.height == 100 } == true)
    }

    @Test("Letting go after a resize gives the size it ended with")
    func letGoAfterResize() {
        let gesture = Gesture(zone: .topRight, mouse: Self.grab, start: Self.start)
        let place = gesture.place(letGoAt: CGRect(x: 450, y: 150, width: 500, height: 160), in: Self.around, home: Self.home, current: Self.current)
        // The centre is 700, the window's 600, and the bottom is 50 above the window's.
        #expect(place == PlaceTests.place(100, 50, 500, 160))
    }
}
