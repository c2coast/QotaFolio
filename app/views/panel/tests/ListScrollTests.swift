@testable import QotaFolioKit
import Testing

/// Where the panel's list scrolls to show an opened card, on lists made up here: the slab holds 704 points, 44 of them
/// the footer's, so a long list shows 660. A card is shown with 12 points around it.
@Suite("The list scrolls to an opened card")
struct ListScrollTests {
    static func offset(_ list: ListScroll, _ card: ClosedRange<Double>) -> Double {
        list.offset(showing: card, margin: 12, maxHeight: 704)
    }

    /// Twenty lines are 617 points, and the eighteenth, opened from 28 points to 352, makes the list's content 973. It
    /// lies from 539 to 891, so with its margin it ends at 903, and 903 - 660 = 243.
    @Test("A card that opens below the fold scrolls until its bottom shows, and no further")
    func belowTheFold() {
        #expect(Self.offset(ListScroll(offset: 0, contentHeight: 973, footerHeight: 44), 539...891) == 243)
    }

    @Test("A card that shows whole scrolls nothing, wherever the list stands", arguments: [0, 100, 188.0])
    func alreadyShown(offset: Double) {
        #expect(Self.offset(ListScroll(offset: offset, contentHeight: 973, footerHeight: 44), 200...552) == offset)
    }

    /// Its top is at 200 and the list stands at 300: with its margin it shows from 188.
    @Test("A card cut at the top scrolls back until its top shows")
    func aboveTheFold() {
        #expect(Self.offset(ListScroll(offset: 300, contentHeight: 973, footerHeight: 44), 200...552) == 188)
    }

    @Test("A card taller than the list shows its top, from above and from below")
    func tallerThanTheList() {
        #expect(Self.offset(ListScroll(offset: 0, contentHeight: 2000, footerHeight: 44), 500...1200) == 488)
        #expect(Self.offset(ListScroll(offset: 900, contentHeight: 2000, footerHeight: 44), 500...1200) == 488)
    }

    /// The last card ends 12 points before the content does, so the end is as far as the list goes. The first starts 12
    /// points in, so the start is.
    @Test("The first card and the last scroll to the list's ends, and not past them")
    func ends() {
        #expect(Self.offset(ListScroll(offset: 0, contentHeight: 973, footerHeight: 44), 620...965) == 973 - 660)
        #expect(Self.offset(ListScroll(offset: 200, contentHeight: 973, footerHeight: 44), 5...340) == 0)
    }

    /// Three lines are high enough for a slab of 143 points, and the last of them opened makes a content of 440. The slab
    /// is still growing to it, and will show it whole.
    @Test("A short list that grows to show the whole card scrolls nothing")
    func shortList() {
        #expect(Self.offset(ListScroll(offset: 0, contentHeight: 440, footerHeight: 44), 74...428) == 0)
    }

    @Test("A travel goes from its start to its end as the curve goes from one whole number to the next")
    func travel() {
        let travel = ListTravel().next(from: 40, to: 240, now: 0)
        #expect(travel.leg == 1)
        #expect([0, 0.25, 0.5, 1].map(travel.offset(at:)) == [40, 90, 140, 240])
        let back = travel.next(from: 240, to: 0, now: 1)
        #expect([1, 1.5, 2].map(back.offset(at:)) == [240, 120, 0])
    }

    /// Three quarters of the way from 0 to 200 the list is at 150, and it is sent back to 50. The curve goes on from
    /// 0.75 to 2, so the new travel must give 150 at 0.75, where the list is, and 50 at 2, and move evenly between.
    @Test("A travel that interrupts another goes on from where the list is")
    func interrupted() {
        let first = ListTravel().next(from: 0, to: 200, now: 0)
        #expect(first.offset(at: 0.75) == 150)
        let second = first.next(from: 150, to: 50, now: 0.75)
        #expect(abs(second.offset(at: 0.75) - 150) < 0.001)
        #expect(abs(second.offset(at: 1.375) - 100) < 0.001)
        #expect(second.offset(at: 2) == 50)
    }
}
