import CoreGraphics
@testable import DeckWindow
import Testing

/// The follower on a clock the test gives it, in milliseconds from a start of 0.
@Suite("The follower")
struct FollowerTests {
    static let frame = CGRect(x: 100, y: 100, width: 400, height: 300)
    static let elsewhere = CGRect(x: 170, y: 50, width: 400, height: 300)

    static func ms(_ n: Int) -> Duration { .milliseconds(n) }

    /// A follower whose Deck shows and whose first look, at 0, found `frame`.
    static func watching() -> Follower {
        var follower = Follower()
        follower.deck(shown: true)
        _ = follower.read(frame, mouseDown: false, now: ms(0))
        return follower
    }

    @Test("While no Deck shows nothing loops, and a look or a mouse-down changes nothing")
    func hidden() {
        var follower = Follower()
        #expect(follower.rate == .off)
        #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(0)) == .none)
        follower.mouseDown(at: CGPoint(x: 200, y: 200), now: Self.ms(0))
        follower.notice(now: Self.ms(0))
        #expect(follower.rate == .off)
    }

    @Test("While a Deck shows and nothing moves, a slow look, whose first answer is the window's frame")
    func still() {
        var follower = Follower()
        follower.deck(shown: true)
        #expect(follower.rate == .slow)
        #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(0)) == .moved(Self.frame))
        #expect(follower.rate == .slow)
        for t in [250, 500, 750, 10_000] {
            #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(t)) == .none)
            #expect(follower.rate == .slow)
        }
        #expect(Follower.slowInterval == .milliseconds(250))
    }

    @Test("A slow look that finds the window elsewhere starts the moving, and 100 ms with the frame held stops it")
    func movingByASlowLook() {
        var follower = Self.watching()
        #expect(follower.read(Self.elsewhere, mouseDown: false, now: Self.ms(500)) == .moved(Self.elsewhere))
        #expect(follower.rate == .frame)
        for t in [516, 533, 599] {
            #expect(follower.read(Self.elsewhere, mouseDown: false, now: Self.ms(t)) == .none)
            #expect(follower.rate == .frame)
        }
        #expect(follower.read(Self.elsewhere, mouseDown: false, now: Self.ms(600)) == .none)
        #expect(follower.rate == .slow)
    }

    @Test("Each change of the frame while it moves puts back the 100 ms")
    func eachChange() {
        var follower = Self.watching()
        _ = follower.read(Self.elsewhere, mouseDown: false, now: Self.ms(500))
        let again = Self.elsewhere.offsetBy(dx: 10, dy: 0)
        #expect(follower.read(again, mouseDown: false, now: Self.ms(590)) == .moved(again))
        #expect(follower.read(again, mouseDown: false, now: Self.ms(689)) == .none)
        #expect(follower.rate == .frame)
        #expect(follower.read(again, mouseDown: false, now: Self.ms(690)) == .none)
        #expect(follower.rate == .slow)
    }

    @Test("A mouse-down inside the window's frame, grown by 8, starts the moving, and one outside does not")
    func mouseDownInside() {
        // The frame is 100 to 500 by 100 to 400, so the reach is 92 up to, and not including, 508 by 92 up to 408.
        for inside in [CGPoint(x: 300, y: 200), CGPoint(x: 92, y: 92), CGPoint(x: 507.9, y: 407.9), CGPoint(x: 92, y: 250)] {
            var follower = Self.watching()
            follower.mouseDown(at: inside, now: Self.ms(100))
            #expect(follower.rate == .frame)
        }
        for outside in [CGPoint(x: 91.9, y: 200), CGPoint(x: 508, y: 200), CGPoint(x: 300, y: 91.9), CGPoint(x: 300, y: 408), CGPoint(x: 0, y: 0)] {
            var follower = Self.watching()
            follower.mouseDown(at: outside, now: Self.ms(100))
            #expect(follower.rate == .slow)
        }
    }

    @Test("While the mouse is down the follower keeps looking, however still the frame; 100 ms after the last look with the mouse down it stops")
    func mouseHeld() {
        var follower = Self.watching()
        follower.mouseDown(at: CGPoint(x: 300, y: 200), now: Self.ms(100))
        for t in [116, 132, 1000, 5000] {
            #expect(follower.read(Self.frame, mouseDown: true, now: Self.ms(t)) == .none)
            #expect(follower.rate == .frame)
        }
        // The last look with the mouse down was at 5000.
        #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(5016)) == .none)
        #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(5099)) == .none)
        #expect(follower.rate == .frame)
        #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(5100)) == .none)
        #expect(follower.rate == .slow)
    }

    @Test("A notice from the system starts the moving")
    func notice() {
        var follower = Self.watching()
        follower.notice(now: Self.ms(40))
        #expect(follower.rate == .frame)
        #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(139)) == .none)
        #expect(follower.rate == .frame)
        #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(140)) == .none)
        #expect(follower.rate == .slow)
    }

    @Test("A window that leaves the list is gone, and when it comes back it is moved there")
    func goneAndBack() {
        var follower = Self.watching()
        #expect(follower.read(nil, mouseDown: false, now: Self.ms(250)) == .gone)
        #expect(follower.rate == .frame)
        #expect(follower.read(nil, mouseDown: false, now: Self.ms(266)) == .none)
        #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(500)) == .moved(Self.frame))
    }

    @Test("A window that is gone when the Deck shows says so at the first look, and does not start the moving")
    func goneAtTheFirstLook() {
        var follower = Follower()
        follower.deck(shown: true)
        #expect(follower.read(nil, mouseDown: false, now: Self.ms(0)) == .gone)
        #expect(follower.rate == .slow)
    }

    @Test("While the owner drags the Deck the follower stands still, and a look afterwards sets the Deck's frame")
    func ownerDrag() {
        var follower = Self.watching()
        follower.ownerDrag(true)
        #expect(follower.rate == .off)
        #expect(follower.read(Self.elsewhere, mouseDown: true, now: Self.ms(250)) == .none)
        follower.mouseDown(at: CGPoint(x: 300, y: 200), now: Self.ms(260))
        follower.notice(now: Self.ms(270))
        #expect(follower.rate == .off)
        follower.ownerDrag(false)
        #expect(follower.rate == .slow)
        #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(500)) == .moved(Self.frame))
        #expect(follower.rate == .slow)
    }

    @Test("A drag of the Deck while the window moves is let go back to the slow look")
    func ownerDragFromMoving() {
        var follower = Self.watching()
        follower.notice(now: Self.ms(10))
        follower.ownerDrag(true)
        #expect(follower.rate == .off)
        follower.ownerDrag(false)
        #expect(follower.rate == .slow)
    }

    @Test("When the Deck hides the loop stops, and when it shows again the first look says where the window is")
    func hideAndShow() {
        var follower = Self.watching()
        follower.notice(now: Self.ms(10))
        follower.deck(shown: false)
        #expect(follower.rate == .off)
        #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(50)) == .none)
        follower.deck(shown: true)
        #expect(follower.rate == .slow)
        #expect(follower.read(Self.frame, mouseDown: false, now: Self.ms(100)) == .moved(Self.frame))
    }

    @Test("Showing a Deck that shows already changes nothing, and the owner cannot drag a Deck that is hidden")
    func repeated() {
        var follower = Self.watching()
        follower.notice(now: Self.ms(10))
        follower.deck(shown: true)
        #expect(follower.rate == .frame)
        var hidden = Follower()
        hidden.ownerDrag(true)
        #expect(hidden.rate == .off)
        hidden.deck(shown: true)
        #expect(hidden.rate == .slow)
    }
}
