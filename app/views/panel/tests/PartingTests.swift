@testable import QotaFolioKit
import Testing

/// How the resting cards part, on a list of five. The carried card is 100 points high and the gap between two cards is 8, so a
/// card that steps aside goes 108. The gap after a card is one more than its own.
@Suite("The cards part for a carried one")
struct PartingTests {
    @Test("The cards between the carried one and its landing step aside by its height and a gap, and the others stay", arguments: [
        // The second card is carried. Down past two cards, down to the end, up to the top, and nowhere: the gap before it and the
        // gap after it are both its own place.
        (1, 4, [0, 0, -108, -108, 0]), (1, 5, [0, 0, -108, -108, -108]), (1, 0, [108, 0, 0, 0, 0]), (1, 1, [0, 0, 0, 0, 0]), (1, 2, [0, 0, 0, 0, 0]),
        // The last card, up past three and up past one.
        (4, 1, [0, 108, 108, 108, 0]), (4, 3, [0, 0, 0, 108, 0]),
        // The first card, down past one and to the end.
        (0, 2, [0, -108, 0, 0, 0]), (0, 5, [0, -108, -108, -108, -108.0]),
    ])
    func parts(from: Int, gap: Int, offsets: [Double]) {
        #expect((0..<5).map { parting(at: $0, from: from, toGap: gap, height: 100, cardGap: 8) } == offsets)
    }

    @Test("Before the list knows how high the carried card is, no card steps aside")
    func unknownHeight() {
        #expect((0..<5).allSatisfy { parting(at: $0, from: 0, toGap: 5, height: nil, cardGap: 8) == 0 })
    }
}
