import CoreGraphics
@testable import DeckWindow
import Testing

/// A window of 1000 by 600 with its bottom left at 100,100, on a screen of 1920 by 1080 whose visible frame starts at 0,0.
@Suite("A place and the Deck's frame")
struct PlaceTests {
    static let window = CGRect(x: 100, y: 100, width: 1000, height: 600)
    static let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    static let small = Smallest(CGSize(width: 300, height: 100))

    static func around(window: CGRect = window, screen: CGRect = screen, smallest: Smallest = small) -> Surroundings {
        Surroundings(window: window, screen: screen, smallest: smallest)
    }

    /// Home over the window of `around`, as shown: the home place's frame there.
    static func home(_ around: Surroundings) -> CGRect {
        Home.place(in: around.window).frame(in: around)
    }

    static func place(_ dx: Double, _ dy: Double, _ width: Double, _ height: Double) -> Place {
        Place(dx: dx, dy: dy, width: width, height: height)!
    }

    @Test("A place is the Deck's offset from the window's bottom centre, so the Deck keeps it when the window moves")
    func offsetFromBottomCentre() {
        // The window's centre is at x 600. The Deck's centre is at 650 and its left is at 450. Its bottom is at 120.
        let place = Self.place(50, 20, 400, 120)
        #expect(place.frame(in: Self.around()) == CGRect(x: 450, y: 120, width: 400, height: 120))
        let moved = Self.window.offsetBy(dx: 70, dy: -50)
        #expect(place.frame(in: Self.around(window: moved)) == CGRect(x: 520, y: 70, width: 400, height: 120))
    }

    @Test("The place of a frame is the place that gives the frame back")
    func roundTrip() {
        let frame = CGRect(x: 450, y: 120, width: 400, height: 120)
        let place = Place(frame: frame, in: Self.window)
        #expect(place == Self.place(50, 20, 400, 120))
        #expect(place?.frame(in: Self.around()) == frame)
    }

    @Test("A place needs a size, and nothing in it is infinite or not a number")
    func invalid() {
        #expect(Place(dx: 0, dy: 0, width: 0, height: 10) == nil)
        #expect(Place(dx: 0, dy: 0, width: 10, height: -1) == nil)
        #expect(Place(dx: .infinity, dy: 0, width: 10, height: 10) == nil)
        #expect(Place(dx: 0, dy: .nan, width: 10, height: 10) == nil)
    }

    @Test("The frame is kept on the screen at its right edge, its top and its bottom, and at the left")
    func keptOnScreen() {
        // A window at the right edge: its centre is at 1700, the Deck's at 1800, so its left is 1600 and its right 2000.
        let right = CGRect(x: 1500, y: 100, width: 400, height: 600)
        #expect(Self.place(100, 20, 400, 120).frame(in: Self.around(window: right)) == CGRect(x: 1520, y: 120, width: 400, height: 120))
        // The Deck's bottom is at 100 - 120 = -20, and 0 is the screen's.
        #expect(Self.place(0, -120, 400, 120).frame(in: Self.around()) == CGRect(x: 400, y: 0, width: 400, height: 120))
        // The top: the bottom at 100 + 900 = 1000, and the Deck is 120 tall, so its top would be at 1120, past 1080.
        #expect(Self.place(0, 900, 400, 120).frame(in: Self.around()) == CGRect(x: 400, y: 960, width: 400, height: 120))
        // The left: the Deck's centre is at 600 - 700 = -100, so its left is at -300.
        #expect(Self.place(-700, 20, 400, 120).frame(in: Self.around()) == CGRect(x: 0, y: 120, width: 400, height: 120))
    }

    @Test("A screen that does not start at the origin keeps the Deck inside it")
    func secondScreen() {
        let screen = CGRect(x: 1920, y: 0, width: 1440, height: 900)
        let window = CGRect(x: 3000, y: 100, width: 600, height: 500)
        // The window's centre is 3300, the Deck's 3400, its left 3200 and its right 3600, past the screen's 3360.
        #expect(Self.place(100, 20, 400, 120).frame(in: Self.around(window: window, screen: screen)) == CGRect(x: 2960, y: 120, width: 400, height: 120))
    }

    @Test("A Deck larger than the screen is cut to it")
    func largerThanScreen() {
        let frame = Self.place(0, 0, 3000, 2000).frame(in: Self.around(smallest: Smallest(CGSize(width: 10, height: 10))))
        #expect(frame == CGRect(x: 0, y: 0, width: 1920, height: 1080))
    }

    @Test("When the smallest size is larger than the place's, the Deck grows about its bottom centre and the place keeps its size")
    func growsAboutBottomCentre() {
        // 200 by 100 holds 250 by 150, the one corner. The bottom centre stays at x 600 and y 120.
        let place = Self.place(0, 20, 200, 100)
        let frame = place.frame(in: Self.around(smallest: Smallest(CGSize(width: 250, height: 150))))
        #expect(frame == CGRect(x: 475, y: 120, width: 250, height: 150))
        #expect(place == Self.place(0, 20, 200, 100))
        // With a smaller count of cards the Deck is back at the owner's size.
        #expect(place.frame(in: Self.around(smallest: Smallest(CGSize(width: 100, height: 50)))) == CGRect(x: 500, y: 120, width: 200, height: 100))
    }

    @Test("Home is at the window's bottom right: two thirds of its width, a margin in from its right and up from its bottom")
    func home() {
        // The window is 1000 wide, so the Deck is 670. Its right is at 1100 - 16 = 1084, so its left is at 414 and its
        // centre at 749, which is 149 right of the window's 600. Its bottom is 100 + 16, and it is 180 tall.
        let home = Home.place(in: Self.window)
        #expect(home == Self.place(149, 16, 670, 180))
        #expect(home.frame(in: Self.around()) == CGRect(x: 414, y: 116, width: 670, height: 180))
    }

    @Test("A drop within 14 points of home in the centre, the bottom, the width and the height snaps home, and 14 does not")
    func snaps() {
        let home = CGRect(x: 414, y: 116, width: 670, height: 180)
        #expect(Home.snaps(CGRect(x: 418, y: 120, width: 664, height: 185), home: Self.home(Self.around())))
        #expect(Home.snaps(home, home: Self.home(Self.around())))
        // The centre is 749 as home's is, and the width is 14 off: not within.
        #expect(!Home.snaps(CGRect(x: 407, y: 116, width: 684, height: 180), home: Self.home(Self.around())))
        #expect(!Home.snaps(home.offsetBy(dx: 14, dy: 0), home: Self.home(Self.around())))
        #expect(!Home.snaps(home.offsetBy(dx: 0, dy: -14), home: Self.home(Self.around())))
        #expect(Home.snaps(home.offsetBy(dx: 13.9, dy: 13.9), home: Self.home(Self.around())))
    }

    @Test("Home is the frame as shown: grown by the smallest size, so a drop at what the owner sees snaps")
    func snapsToShownHome() {
        let around = Self.around(smallest: Smallest(CGSize(width: 300, height: 200)))
        // The home size 670 by 180 grows to 670 by 200 and the Deck is as shown at 414,116.
        #expect(Home.snaps(CGRect(x: 414, y: 116, width: 670, height: 200), home: Self.home(around)))
        #expect(!Home.snaps(CGRect(x: 414, y: 116, width: 670, height: 180), home: Self.home(around)))
    }
}
