@testable import QotaFolioKit
import Testing

/// Where the panel's list scrolls to show an opened card, on lists made up here. The list may be 704 points high, 44 of them
/// the footer's, so a long one shows 660, but for the test of a short screen, which says its own heights. A card is shown with
/// 12 points around it.
@Suite("The list scrolls to an opened card")
struct ListScrollTests {
    static func offset(_ list: ListScroll, _ card: ClosedRange<Double>) -> Double {
        list.offset(showing: card, margin: 12, maxHeight: 704)
    }

    /// The list's content is 973 points and the slab shows 660 of them. The opened card lies from 539 to 891, so with its
    /// margin it ends at 903, and 903 - 660 = 243.
    @Test("A card that opens below the fold scrolls until its bottom shows, and no further")
    func belowTheFold() {
        #expect(Self.offset(ListScroll(offset: 0, contentHeight: 973, footerHeight: 44), 539...891) == 243)
    }

    /// The same list and card on a screen that leaves the slab 551 points: 507 show above the footer, and 903 - 507 = 396.
    /// Under a row of 81 points the list has 470, of which 426 show, and 903 - 426 = 477.
    @Test("On a short screen the card scrolls further, until its bottom shows above the footer there", arguments: [(551, 396), (470, 477.0)])
    func onAShortScreen(maxHeight: Double, offset: Double) {
        let list = ListScroll(offset: 0, contentHeight: 973, footerHeight: 44)
        #expect(list.offset(showing: 539...891, margin: 12, maxHeight: maxHeight) == offset)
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

    /// The last card ends 8 points before the content does, nearer than its margin, so the end is as far as the list goes.
    /// The first starts 5 points in, so the start is.
    @Test("The first card and the last scroll to the list's ends, and not past them")
    func ends() {
        #expect(Self.offset(ListScroll(offset: 0, contentHeight: 973, footerHeight: 44), 620...965) == 973 - 660)
        #expect(Self.offset(ListScroll(offset: 200, contentHeight: 973, footerHeight: 44), 5...340) == 0)
    }

    /// A short list whose last card has opened has a content of 440 points, which the slab can show whole. The slab is
    /// still growing to it.
    @Test("A short list that grows to show the whole card scrolls nothing")
    func shortList() {
        #expect(Self.offset(ListScroll(offset: 0, contentHeight: 440, footerHeight: 44), 74...428) == 0)
    }

    /// A content of 617 points all shows, so the list can only stand at its start. A content of 973 can stand anywhere up
    /// to 973 - 660 = 313.
    @Test("The nearest offset a list can have is the one asked for, or its end")
    func nearest() {
        #expect(ListScroll(offset: 243, contentHeight: 617, footerHeight: 44).offset(nearest: 100, maxHeight: 704) == 0)
        let long = ListScroll(offset: 0, contentHeight: 973, footerHeight: 44)
        #expect([0, 100, 400].map { long.offset(nearest: $0, maxHeight: 704) } == [0, 100, 313])
    }

    /// The list stands at 40 and goes to 240, 200 points on. Then the person scrolls it to 60, and it goes to 0: the
    /// curve is still at 200 and goes to 140, 60 points back.
    @Test("A travel goes from where the list is to its end, point for point with the curve")
    func travel() {
        let travel = ListTravel().next(from: 40, to: 240, now: 0)
        #expect(travel.reach == 200)
        #expect([0, 50, 200].map(travel.offset(at:)) == [40, 90, 240])
        let back = travel.next(from: 60, to: 0, now: 200)
        #expect(back.reach == 140)
        #expect([200, 170, 140].map(back.offset(at:)) == [60, 30, 0])
    }

    /// At 150 on its way from 0 to 200 the list is sent to 50. The curve is at 150 too, and a point of it is a point
    /// of the list before and after, so the speed the curve has is the list's.
    @Test("A travel that interrupts another goes on from where the list is, at the speed it has")
    func interrupted() {
        let first = ListTravel().next(from: 0, to: 200, now: 0)
        #expect(first.isUnderWay(at: 150))
        let second = first.next(from: 150, to: 50, now: 150)
        #expect([150, 151, 50].map(second.offset(at:)) == [150, 151, 50])
        #expect(second.reach == 50)
        #expect(first.start == 0 && second.start == 150)
    }

    /// Given up at 50 of 200, with the list at 90, which the person scrolls to 30. The curve runs on, and at 120 a card is
    /// opened that belongs at 230: the list goes from 30 to 230 as the curve goes from 120 to 320.
    @Test("A travel that is given up is over, and the next one starts from where the person put the list")
    func givenUp() {
        let givenUp = ListTravel().next(from: 40, to: 240, now: 0).givenUp()
        #expect(!givenUp.isUnderWay(at: 50))
        let next = givenUp.next(from: 30, to: 230, now: 120)
        #expect(next.isUnderWay(at: 120) && next.reach == 320)
        #expect([120, 220, 320].map(next.offset(at:)) == [30, 130, 230])
        #expect(!ListTravel().isUnderWay(at: 0))
    }
}
