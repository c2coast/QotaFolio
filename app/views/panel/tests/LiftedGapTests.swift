import QotaFolioKit
import Testing

/// Where a carried card would land, worked out by hand: a neighbour gives way once the card's centre is past the half of the way
/// to the neighbour's place. The gap between two cards is 10.
@Suite("A carried card's landing")
struct LiftedGapTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let heights: [Double?]
        let card: Int
        let carried: Double
        let gap: Int
        var testDescription: String { "card \(card) of \(heights.map { $0.map { "\($0)" } ?? "unknown" }) by \(carried)" }
    }

    static let cases = [
        // Three cards alike. A place is 110 from the next, so the half is 55. The gap after a card is one more than its own.
        Case(heights: [100, 100, 100], card: 0, carried: 0, gap: 0),
        Case(heights: [100, 100, 100], card: 0, carried: 54, gap: 0),
        Case(heights: [100, 100, 100], card: 0, carried: 56, gap: 2),
        Case(heights: [100, 100, 100], card: 0, carried: 900, gap: 3),
        Case(heights: [100, 100, 100], card: 1, carried: 0, gap: 1),
        Case(heights: [100, 100, 100], card: 1, carried: -56, gap: 0),
        Case(heights: [100, 100, 100], card: 1, carried: 56, gap: 3),
        Case(heights: [100, 100, 100], card: 2, carried: -54, gap: 2),
        Case(heights: [100, 100, 100], card: 2, carried: -56, gap: 1),
        Case(heights: [100, 100, 100], card: 2, carried: -900, gap: 0),
        // Past a tall neighbour the place is 310 away, so the half is 155, and past a short one it is 55 still.
        Case(heights: [100, 300], card: 0, carried: 154, gap: 0),
        Case(heights: [100, 300], card: 0, carried: 156, gap: 2),
        Case(heights: [300, 100], card: 0, carried: 56, gap: 2),
        // A neighbour of unknown height counts as none, so its place is the gap away, and the half is 5.
        Case(heights: [100, nil], card: 0, carried: 4, gap: 0),
        Case(heights: [100, nil], card: 0, carried: 6, gap: 2),
        // A card that has left the list lands where it was.
        Case(heights: [100], card: 1, carried: 56, gap: 1),
    ]

    @Test("A neighbour gives way when the card is past the half of the way to its place", arguments: cases)
    func lands(_ expected: Case) {
        #expect(liftedGap(from: expected.card, translation: expected.carried, heights: expected.heights, gap: 10) == expected.gap)
    }
}
