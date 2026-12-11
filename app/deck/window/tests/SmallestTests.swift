import CoreGraphics
@testable import DeckWindow
import Testing

/// A staircase of three corners, worked out by hand: a tall one, a middle one and a wide one.
/// Allowed: 100 by 300 or more, 200 by 150 or more, or 400 by 80 or more.
@Suite("The smallest sizes")
struct SmallestTests {
    static let steps = Smallest(CGSize(width: 400, height: 80), [CGSize(width: 100, height: 300), CGSize(width: 200, height: 150)])

    @Test("The corners are kept from the narrowest, and a corner that holds another is dropped")
    func corners() {
        #expect(Self.steps.corners == [CGSize(width: 100, height: 300), CGSize(width: 200, height: 150), CGSize(width: 400, height: 80)])
        let crowded = Smallest(CGSize(width: 300, height: 200), [CGSize(width: 250, height: 150), CGSize(width: 300, height: 200), CGSize(width: 120, height: 400)])
        #expect(crowded.corners == [CGSize(width: 120, height: 400), CGSize(width: 250, height: 150)])
    }

    @Test("A size is allowed when it holds a corner in both its width and its height")
    func allows() {
        #expect(Self.steps.allows(CGSize(width: 200, height: 150)))
        #expect(Self.steps.allows(CGSize(width: 400, height: 80)))
        #expect(Self.steps.allows(CGSize(width: 100, height: 300)))
        #expect(!Self.steps.allows(CGSize(width: 199, height: 150)))
        #expect(!Self.steps.allows(CGSize(width: 399, height: 100)))
        #expect(!Self.steps.allows(CGSize(width: 99, height: 900)))
    }

    @Test("The smallest allowed size that holds a size is the one of least area, and an allowed size is its own")
    func fitting() {
        // 150 by 100 holds: 150 by 300 = 45000, 200 by 150 = 30000, 400 by 100 = 40000.
        #expect(Self.steps.fitting(CGSize(width: 150, height: 100)) == CGSize(width: 200, height: 150))
        #expect(Self.steps.fitting(CGSize(width: 250, height: 160)) == CGSize(width: 250, height: 160))
        // 100 by 100: 100 by 300 = 30000 and 200 by 150 = 30000 tie, and the narrower wins.
        #expect(Self.steps.fitting(CGSize(width: 100, height: 100)) == CGSize(width: 100, height: 300))
        #expect(Self.steps.fitting(CGSize(width: 10, height: 10)) == CGSize(width: 100, height: 300))
    }

    @Test("Dragging the width stops at the narrowest allowed width for the height")
    func clampWidth() {
        // At height 150 the corners that fit are 200 by 150 and 400 by 80: 120 is 80 from the first, 280 from the second.
        #expect(Self.steps.clamped(CGSize(width: 120, height: 150), free: .width) == CGSize(width: 200, height: 150))
        #expect(Self.steps.clamped(CGSize(width: 350, height: 150), free: .width) == CGSize(width: 350, height: 150))
    }

    @Test("Dragging the height stops at the shortest allowed height for the width")
    func clampHeight() {
        // At width 250 the corners that fit are 100 by 300 and 200 by 150: 90 is 60 from 150, 210 from 300.
        #expect(Self.steps.clamped(CGSize(width: 250, height: 90), free: .height) == CGSize(width: 250, height: 150))
    }

    @Test("Dragging a corner stops at the allowed size nearest to it")
    func clampBoth() {
        // 150 by 100: to 100 by 300 is 200 away, to 200 by 150 is 50 and 50, to 400 by 100 is 250 away.
        #expect(Self.steps.clamped(CGSize(width: 150, height: 100), free: [.width, .height]) == CGSize(width: 200, height: 150))
        #expect(Self.steps.clamped(CGSize(width: 500, height: 500), free: [.width, .height]) == CGSize(width: 500, height: 500))
    }

    @Test("A fixed axis below every corner leaves the nearest size that holds it, and no state without an answer")
    func fixedAxisTooSmall() {
        #expect(Self.steps.clamped(CGSize(width: 300, height: 50), free: .width) == CGSize(width: 400, height: 80))
    }
}
