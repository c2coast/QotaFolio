import CoreGraphics
@testable import DeckWindow
import Testing

/// The hide button is 16 square. It lies 6 from the Deck's left edge, where the left edge's band ends, and 16 from its
/// top, where the corner's square ends. With y growing up, its square starts 32 below the top.
@Suite("The hide button's zone")
struct HideZoneTests {
    static func zone(_ x: Double, _ y: Double, in size: CGSize, hideShows: Bool = true) -> Zone? {
        Zone.at(CGPoint(x: x, y: y), in: size, hideShows: hideShows)
    }

    @Test("It lies at the top left, right of the left edge's band and under the corner's square")
    func ordinary() {
        // 400 by 200: from 6 to 22 across, and from 168 to 184 up.
        let size = CGSize(width: 400, height: 200)
        #expect(Zone.hideSquare(in: size) == CGRect(x: 6, y: 168, width: 16, height: 16))
        #expect(Self.zone(14, 176, in: size) == .hide)
        #expect(Self.zone(6, 168, in: size) == .hide)
        #expect(Self.zone(21.9, 183.9, in: size) == .hide)
        // One step out of it on each side: the left band, the corner's square, and the Deck.
        #expect(Self.zone(5.9, 176, in: size) == .left)
        #expect(Self.zone(14, 184.1, in: size) == .topLeft)
        #expect(Self.zone(22, 176, in: size) == .move)
        #expect(Self.zone(14, 167.9, in: size) == .move)
    }

    @Test("Where the button does not show, its square moves the Deck")
    func notShowing() {
        #expect(Self.zone(14, 176, in: CGSize(width: 400, height: 200), hideShows: false) == .move)
    }

    @Test("The smallest sizes the page gives for three cards, a column and a row, both hold it")
    func smallest() {
        // One column: 92 and 8 on each side, by three times 46, two gaps of 8 and 8 at each end. 170 - 32 = 138.
        let column = CGSize(width: 108, height: 170)
        #expect(Zone.hideSquare(in: column) == CGRect(x: 6, y: 138, width: 16, height: 16))
        #expect(Self.zone(14, 146, in: column) == .hide)
        // One row: three times 92, two gaps and the sides, by 46 and the ends. 62 - 32 = 30.
        let row = CGSize(width: 308, height: 62)
        #expect(Zone.hideSquare(in: row) == CGRect(x: 6, y: 30, width: 16, height: 16))
        #expect(Self.zone(14, 38, in: row) == .hide)
        #expect(Self.zone(14, 29.9, in: row) == .move)
        #expect(Self.zone(14, 15.9, in: row) == .bottomLeft)
    }

    @Test("A Deck too small to hold it clear of every band and corner has none, and the point there resizes or moves it")
    func tooSmall() {
        // Across, 6 and 16 and 6 are 28. Up, 16 and 16 and 16 are 48.
        #expect(Zone.hideSquare(in: CGSize(width: 28, height: 48)) == CGRect(x: 6, y: 16, width: 16, height: 16))
        #expect(Zone.hideSquare(in: CGSize(width: 27, height: 48)) == nil)
        #expect(Zone.hideSquare(in: CGSize(width: 28, height: 47)) == nil)
        #expect(Zone.hideSquare(in: CGSize(width: 1, height: 1)) == nil)
        #expect(Self.zone(14, 30, in: CGSize(width: 400, height: 47)) == .move)
        #expect(Self.zone(14, 32, in: CGSize(width: 400, height: 47)) == .topLeft)
    }

    @Test("It takes no point from a resize: with the button and without it, every band and corner is the same",
          arguments: [CGSize(width: 400, height: 200), CGSize(width: 108, height: 170), CGSize(width: 308, height: 62), CGSize(width: 28, height: 48), CGSize(width: 20, height: 20)])
    func resizesStay(_ size: CGSize) {
        for x in stride(from: 0, through: size.width, by: 0.5) {
            for y in stride(from: 0, through: size.height, by: 0.5) {
                let with = Self.zone(x, y, in: size), without = Self.zone(x, y, in: size, hideShows: false)
                #expect(with == without || (with == .hide && without == .move), "at \(x),\(y)")
            }
        }
    }
}
