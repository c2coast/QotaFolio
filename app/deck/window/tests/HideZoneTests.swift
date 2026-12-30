import CoreGraphics
@testable import DeckWindow
import Testing

/// The hide button is 16 square, 3 from the Deck's top edge and 3 from its right edge. With y growing up, its square
/// starts 19 below the top and 19 left of the right edge.
@Suite("The hide button's zone")
struct HideZoneTests {
    static func zone(_ x: Double, _ y: Double, in size: CGSize, hideShows: Bool = true) -> Zone? {
        Zone.at(CGPoint(x: x, y: y), in: size, hideShows: hideShows)
    }

    static let size = CGSize(width: 400, height: 200)

    @Test("It lies in the top right corner, 3 from each edge")
    func ordinary() {
        // 400 by 200: from 381 to 397 across, and from 181 to 197 up.
        #expect(Zone.hideSquare(in: Self.size) == CGRect(x: 381, y: 181, width: 16, height: 16))
        #expect(Self.zone(389, 189, in: Self.size) == .hide)
        #expect(Self.zone(381, 181, in: Self.size) == .hide)
        #expect(Self.zone(396.9, 196.9, in: Self.size) == .hide)
        // One step out of it on each side: the Deck, the Deck, the right band and the top band.
        #expect(Self.zone(380.9, 189, in: Self.size) == .move)
        #expect(Self.zone(389, 180.9, in: Self.size) == .move)
        #expect(Self.zone(397, 189, in: Self.size) == .right)
        #expect(Self.zone(389, 197, in: Self.size) == .top)
    }

    @Test("The disc lies inside the glass's round corner, and 1 point nearer to the edges it would not")
    func insideTheRoundCorner() throws {
        // The glass's corner is an arc of 18 about 382,182. The disc's radius is 8, so its centre may be 10 from there.
        // It is 7 and 7 away, 9.90. One point nearer to both edges it would be 8 and 8 away, 11.31.
        let square = try #require(Zone.hideSquare(in: Self.size))
        #expect(hypot(square.midX - 382, square.midY - 182) <= 10)
        #expect(hypot(square.midX + 1 - 382, square.midY + 1 - 182) > 10)
    }

    @Test("While it shows, the corner around it resizes the nearer edge alone, and the top edge when both are as near", arguments: [
        // On the strip over the button, and on the strip right of it, from the old corner square's start at 384 and 184.
        (384.1, 198.5, Zone.top), (390, 199, .top), (398.5, 184.1, .right), (399, 190, .right),
        // Where the strips meet: 1 from the right and 2 from the top, then the other way round, then 1 from both.
        (399, 198, .right), (398, 199, .top), (399, 199, .top), (400, 200, .top),
        // Along each edge past the corner, the bands go on as they were, 6 wide.
        (380, 197, .top), (380, 194.1, .top), (380, 194, .move), (397, 180, .right), (394.1, 180, .right), (394, 180, .move),
    ])
    func around(_ x: Double, _ y: Double, _ expected: Zone) {
        #expect(Self.zone(x, y, in: Self.size) == expected)
    }

    @Test("While it does not show, that corner resizes both edges as the others do", arguments: [
        (389, 189, Zone.topRight), (384.1, 184.1, .topRight), (384.1, 198.5, .topRight), (399, 190, .topRight), (400, 200, .topRight),
        // In the button's square but outside the corner's: 384 and 184 are 16 from the edges.
        (382, 182, .move), (384, 184, .move), (382, 196, .top), (396, 182, .right),
    ])
    func notShowing(_ x: Double, _ y: Double, _ expected: Zone) {
        #expect(Self.zone(x, y, in: Self.size, hideShows: false) == expected)
    }

    @Test("The other three corners are the same with it", arguments: [true, false])
    func otherCorners(_ hideShows: Bool) {
        let at = { (x: Double, y: Double) in Self.zone(x, y, in: Self.size, hideShows: hideShows) }
        #expect(at(0, 200) == .topLeft)
        #expect(at(15.9, 184.1) == .topLeft)
        #expect(at(16, 184) == .move)
        #expect(at(0, 0) == .bottomLeft)
        #expect(at(15.9, 15.9) == .bottomLeft)
        #expect(at(400, 0) == .bottomRight)
        #expect(at(384.1, 15.9) == .bottomRight)
        #expect(at(384, 16) == .move)
    }

    @Test("The smallest sizes the page gives for three cards, a column and a row, both hold it")
    func smallest() {
        // One column: 92 and 8 on each side, by three times 46, two gaps of 8 and 8 at each end. 108 - 19 and 170 - 19.
        let column = CGSize(width: 108, height: 170)
        #expect(Zone.hideSquare(in: column) == CGRect(x: 89, y: 151, width: 16, height: 16))
        #expect(Self.zone(97, 159, in: column) == .hide)
        #expect(Self.zone(15.9, 160, in: column) == .topLeft)
        // One row: three times 92, two gaps and the sides, by 46 and the ends. 308 - 19 and 62 - 19.
        let row = CGSize(width: 308, height: 62)
        #expect(Zone.hideSquare(in: row) == CGRect(x: 289, y: 43, width: 16, height: 16))
        #expect(Self.zone(297, 51, in: row) == .hide)
        // Down the right edge: the band beside the button, the band under it, and the corner below.
        #expect(Self.zone(306, 51, in: row) == .right)
        #expect(Self.zone(306, 30, in: row) == .right)
        #expect(Self.zone(297, 15.9, in: row) == .bottomRight)
    }

    @Test("A Deck where it would reach another corner's square has none, and its corner resizes")
    func tooSmall() {
        // 3 and 16 and the other corner's 16 are 35, across and up.
        #expect(Zone.hideSquare(in: CGSize(width: 35, height: 35)) == CGRect(x: 16, y: 16, width: 16, height: 16))
        #expect(Zone.hideSquare(in: CGSize(width: 34, height: 35)) == nil)
        #expect(Zone.hideSquare(in: CGSize(width: 35, height: 34)) == nil)
        #expect(Zone.hideSquare(in: CGSize(width: 1, height: 1)) == nil)
        // 400 by 34: 389,26 is 11 from the right and 8 from the top.
        #expect(Self.zone(389, 26, in: CGSize(width: 400, height: 34)) == .topRight)
    }

    @Test("It changes no point outside the button's square and the corner's own",
          arguments: [CGSize(width: 400, height: 200), CGSize(width: 108, height: 170), CGSize(width: 308, height: 62), CGSize(width: 35, height: 35), CGSize(width: 20, height: 20)])
    func theRestStays(_ size: CGSize) {
        for x in stride(from: 0, through: size.width, by: 0.5) {
            for y in stride(from: 0, through: size.height, by: 0.5) {
                let with = Self.zone(x, y, in: size), without = Self.zone(x, y, in: size, hideShows: false)
                #expect(with == without || with == .hide || (without == .topRight && (with == .top || with == .right)), "at \(x),\(y)")
            }
        }
    }
}
