@testable import QotaFolioKit
import SwiftUI
import Testing

/// When the cards are drawn again, worked out by hand. Times are seconds from Thu 17 December 2026, 14:05 UTC.
@Suite("The panel's clock ticks at each minute's start")
struct MinuteStartsTests {
    static let five = Date(timeIntervalSince1970: 1_797_516_300)

    static func ticks(from start: Double, ahead offset: Double) -> [Double] {
        minuteStarts(from: five + start, on: AppClock(offset: offset)).prefix(3).map { $0.timeIntervalSince(five) }
    }

    @Test("On the Mac's own clock it ticks from the start of the minute that it is, and then every sixty seconds", arguments: [0, 0.5, 40, 59.9])
    func ownClock(start: Double) {
        #expect(Self.ticks(from: start, ahead: 0) == [0, 60, 120])
    }

    /// The app's clock says a minute's start 25 seconds before the Mac's does, so at 35 seconds past the Mac's minute. At 50 seconds
    /// past, the app's says 15 past the next minute, which began at 35. At 10 past, it says 35, of a minute that began 25 before.
    @Test("On a clock that stands ahead of the Mac's it ticks when that clock's minute starts", arguments: [(50, [35, 95, 155]), (10, [-25, 35, 95.0])])
    func movedClock(start: Double, ticks: [Double]) {
        #expect(Self.ticks(from: start, ahead: 25) == ticks)
    }

    /// A recording's clock stands behind the Mac's by no whole minute. Here it is an hour and 25 seconds.
    @Test("A clock that stands behind ticks at its own minutes too")
    func clockBehind() {
        #expect(Self.ticks(from: 10, ahead: -3625) == [-35, 25, 85])
    }
}
