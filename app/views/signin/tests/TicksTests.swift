import Foundation
@testable import QotaFolioKit
import Testing

/// The dates at which a countdown is drawn again, counted by hand in seconds from its start. SwiftUI never draws the last of
/// them, so the one before the last has to be the one that draws the countdown as over.
@Suite("The ticks of a countdown")
struct TicksTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func seconds(_ dates: UnfoldFirstSequence<Date>) -> [TimeInterval] {
        // A list that never ends would hang the test.
        dates.prefix(20).map { $0.timeIntervalSince(start) }
    }

    @Test("A code's ticks go up to the first second at which it has expired, and one past it", arguments: [
        (3, [0, 1, 2, 3, 4]), (2.5, [0, 1, 2, 3, 4]), (0, [0, 1]), (-60, [0, 1]),
    ] as [(TimeInterval, [TimeInterval])])
    func code(_ expiry: TimeInterval, _ ticks: [TimeInterval]) {
        #expect(seconds(Ticks.ofCode(from: start, until: start + expiry)) == ticks)
    }

    @Test("A wait's ticks go up to the second that gives the button back, and one past it", arguments: [
        (3, [0, 1, 2, 3, 4]), (1, [0, 1, 2]),
    ] as [(Int64, [TimeInterval])])
    func wait(_ remaining: Int64, _ ticks: [TimeInterval]) {
        #expect(seconds(Ticks.ofWait(from: start, seconds: remaining)) == ticks)
    }
}
