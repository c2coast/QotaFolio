@testable import QotaFolioKit
import Testing

/// When the panel's list scrolls by itself, a case for each way that a card can change, worked by hand. A card is 100 points high and stands at 200, unless
/// the case says otherwise. Where the list then stops is held by `ListScrollTests`.
@Suite("When the list scrolls by itself")
struct RestingCardTests {
    static func card(open: Bool = false, ring: Bool = false, _ density: CardDensity = .regular, top: Double = 200, height: Double = 100) -> RestingCard {
        RestingCard(isOpen: open, hasRing: ring, density: density, top: top, bottom: top + height)
    }

    struct Case: CustomTestStringConvertible {
        let testDescription: String
        let before: RestingCard
        let now: RestingCard
        /// Whether no card of the list is open now.
        let noneOpen: Bool
        let then: RestingCard.Scrolling?
    }

    static let cases = [
        // The cards were just made. A card that is made comes from where it is.
        Case(testDescription: "an open card is made", before: card(open: true, height: 350), now: card(open: true, height: 350), noneOpen: false, then: .show(inOneStep: true)),
        Case(testDescription: "a closed card is made", before: card(), now: card(), noneOpen: true, then: nil),
        Case(testDescription: "a closed card is made with the ring", before: card(ring: true), now: card(ring: true), noneOpen: true, then: nil),
        // Open where it was not, or open among cards of the other density.
        Case(testDescription: "a card opens", before: card(), now: card(open: true, height: 350), noneOpen: false, then: .show(inOneStep: false)),
        Case(testDescription: "a card opens by the keyboard", before: card(), now: card(open: true, ring: true, height: 350), noneOpen: false, then: .show(inOneStep: false)),
        Case(testDescription: "the cards become compact round an open one", before: card(open: true, height: 350), now: card(open: true, .compact, top: 80, height: 350), noneOpen: false,
             then: .show(inOneStep: false)),
        Case(testDescription: "the cards become compact with none open", before: card(), now: card(.compact, top: 80, height: 32), noneOpen: true, then: nil),
        // Closed where it was open.
        Case(testDescription: "the open card closes", before: card(open: true, height: 350), now: card(), noneOpen: true, then: .turnBack),
        Case(testDescription: "a card closes because another opens", before: card(open: true, height: 350), now: card(), noneOpen: false, then: nil),
        Case(testDescription: "a person opens a card with the pointer, then closes it with Return", before: card(open: true, height: 350), now: card(ring: true), noneOpen: true,
             then: .turnBack),
        // The ring comes and goes.
        Case(testDescription: "the ring comes to a card", before: card(), now: card(ring: true), noneOpen: true, then: .show(inOneStep: true)),
        Case(testDescription: "the ring comes to the open card", before: card(open: true), now: card(open: true, ring: true), noneOpen: false, then: .show(inOneStep: true)),
        Case(testDescription: "the ring comes to a card that closes because another opens", before: card(open: true, height: 350), now: card(ring: true), noneOpen: false,
             then: .show(inOneStep: true)),
        Case(testDescription: "the ring leaves a card", before: card(ring: true), now: card(), noneOpen: true, then: nil),
        // It only moves or grows.
        Case(testDescription: "a poll adds a row above the open card", before: card(open: true, height: 350), now: card(open: true, top: 222, height: 350), noneOpen: false, then: nil),
        Case(testDescription: "a poll adds a row to the open card", before: card(open: true, height: 350), now: card(open: true, height: 372), noneOpen: false, then: nil),
        Case(testDescription: "a poll moves a closed card", before: card(), now: card(top: 222), noneOpen: true, then: nil),
    ]

    @Test("The list shows a card that opens, turns back for one that closes, and stays for one that only moves", arguments: cases)
    func scrolls(_ expected: Case) {
        #expect(expected.now.scrolling(from: expected.before, noCardIsOpen: expected.noneOpen) == expected.then)
    }
}
