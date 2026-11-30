import Foundation
import Kit
import QotaFolioCore
import Testing

/// Each provider is asked at its own pace, the pace version 1.4.0 asked it at. Every expected value was worked
/// from 1.4.0's table, in `AdaptiveCadence.nominal` and `PollingPolicy.softTTL` at `b55a8a2`: a Claude account
/// is asked every 3 minutes while the panel was opened in the last quarter hour and every 5 in the last hour,
/// and its reading is fresh for 3 minutes; a ChatGPT account every 5 and every 10, fresh for 5. Past the hour
/// the two share the pace: 15 minutes until 4 hours, then 30.
@Suite("The pace of asking")
struct PaceTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let provider: AccountProvider
        let opened: Duration?
        let delay: Duration
        var testDescription: String { "\(provider), the panel opened \(opened.map { "\($0) ago" } ?? "never")" }
    }

    static let tiers: [Case] = [
        Case(provider: .anthropic, opened: .seconds(600), delay: .seconds(180)),
        Case(provider: .anthropic, opened: .seconds(1_800), delay: .seconds(300)),
        Case(provider: .anthropic, opened: .seconds(7_200), delay: .seconds(900)),
        Case(provider: .anthropic, opened: nil, delay: .seconds(1_800)),
        Case(provider: .openai, opened: .seconds(600), delay: .seconds(300)),
        Case(provider: .openai, opened: .seconds(1_800), delay: .seconds(600)),
        Case(provider: .openai, opened: .seconds(14_400), delay: .seconds(1_800)),
    ]

    @Test(arguments: tiers) func `the panel's last opening sets the time to the next asking`(_ wanted: Case) {
        let decision = AdaptiveCadence.decide(Self.input(wanted.provider, opened: wanted.opened))
        #expect(decision.delay == wanted.delay)
        #expect(decision.rationale == .nominalTier)
    }

    @Test func `while the panel is open every provider is asked every three minutes`() {
        for provider in AccountProvider.allCases {
            #expect(AdaptiveCadence.decide(Self.input(provider, visible: true)).delay == .seconds(180))
        }
    }

    /// Half an hour after the panel closed, with the last asking started long enough ago that the tier
    /// alone would ask again in seconds, and a reading 100 seconds old: the asking waits until the reading
    /// is no longer fresh.
    @Test(arguments: [(AccountProvider.anthropic, Duration.seconds(80)), (.openai, .seconds(200))])
    func `an asking waits while the newest reading is fresh`(_ provider: AccountProvider, _ wait: Duration) {
        let started: Duration = provider == .anthropic ? .seconds(290) : .seconds(590)
        let decision = AdaptiveCadence.decide(Self.input(provider, opened: .seconds(1_800), started: started, age: .seconds(100)))
        #expect(decision.delay == wait)
        #expect(decision.rationale == .softTTLFloored)
    }

    static func input(_ provider: AccountProvider, visible: Bool = false, opened: Duration? = nil,
                      started: Duration? = nil, age: Duration? = nil) -> CadenceInput {
        CadenceInput(provider: provider, isPanelVisible: visible, timeSinceLastPanelOpen: opened,
                     isLowPowerModeEnabled: false, thermalPressure: .nominal, timeSinceLastRequestStart: started,
                     cacheAge: age, hardNotBefore: .zero, consecutiveFailures: 0, timeUntilEarliestReset: nil)
    }
}
