import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// Random days through the pace: one account a day, Claude or ChatGPT, under random openings of the panel, dark
/// displays, sleeps, Refreshes, networks that come back, changes of power and heat, and reports of work, with
/// answers that read, refuse with or without a wait, fail, or change nothing. The run is seeded, so a failure is
/// the same each time.
@Suite("The pace over random days")
struct DaysTests {
    @Test func `no account is asked twice within 180 seconds, and nothing is due while it is dark and unmarked or the Mac sleeps`() {
        let random = Seeded(0x5EED_1DEA)
        var close: [String] = []
        var held: [String] = []
        var worked = 0
        for day in 0..<200 {
            var account = Rehearsal(pace: AccountPace(provider: random.int(in: 0...1) == 0 ? .anthropic : .openai), takes: .seconds(2))
            account.answer = { at in
                switch random.int(in: 0...99) {
                case 0..<85: .reading(resets: [Polls.moment + at.rawValue.timeIntervalValue + Double(random.int(in: 60...18_000))])
                case 85..<91: .refused(retryAfter: random.int(in: 0...1) == 0 ? nil : .seconds(random.int(in: 1...900)))
                case 91..<93: .unchanged
                default: .failed
                }
            }
            account.attend(.accountAdded)
            var second = 0
            while second < 86_400 {
                second += random.int(in: 1...400)
                account.run(to: second)
                let now = account.now
                switch random.int(in: 0...11) {
                case 0:
                    account.change { $0.isPanelVisible.toggle(); if $0.isPanelVisible { $0.panelOpenedAt = now } }
                    if account.world.isPanelVisible { account.attend(.panelOpened) }
                case 1:
                    account.change { $0.isDark.toggle() }
                    if !account.world.isDark { account.attend(.wake) }
                case 2:
                    account.change { $0.isAsleep.toggle() }
                    if !account.world.isAsleep { account.attend(.wake) }
                case 3: account.attend(.manual)
                case 4: account.attend(.networkRestored)
                case 5: account.change { $0.isLowPowerMode.toggle() }
                case 6: account.change { $0.thermalPressure = [.nominal, .fair, .serious][random.int(in: 0...2)] }
                default: account.mark()
                }
                if let due = account.due, account.world.isAsleep || account.world.isDark && account.pace.markedAt == nil {
                    held.append("day \(day), \(second) s: \(due.trigger) due at \(due.at.rawValue)")
                }
            }
            account.run(to: 86_400)
            for (earlier, later) in zip(account.askings, account.askings.dropFirst()) where later.at - earlier.at < 180 {
                close.append("day \(day): \(earlier.testDescription), then \(later.testDescription)")
            }
            worked += account.askings.count { $0.trigger == .work }
        }
        #expect(close == [])
        #expect(held == [])
        #expect(worked > 1_000)
    }
}

/// SplitMix64: a small generator whose numbers follow from its seed alone.
final class Seeded: RandomNumberGenerator {
    private var state: UInt64

    init(_ seed: UInt64) {
        state = seed
    }

    func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    func int(in range: ClosedRange<Int>) -> Int {
        var generator = self
        return Int.random(in: range, using: &generator)
    }
}
