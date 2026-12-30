import Foundation
@testable import QotaFolioKit
import Testing

/// The wait of a rate limit: Try again is dimmed until the instant the provider named, and the step counts down to it.
///
/// The panel draws every failed step from one place, so SwiftUI keeps the view when a second failure follows the first. A
/// wait held in the view was once the first failure's, which had run out, and Try again was live while the provider still
/// refused. So the instant travels in the failure, and each case here that follows one rate limit with another holds that
/// the answer is the second's alone.
@Suite("The wait of a rate limit")
struct RetryWaitTests {
    let first = ContinuousClock.now

    /// What the step shows, at a moment, of a rate limit that arrived at `arrival` and named a wait of so many seconds.
    private func shown(_ seconds: Int?, arrival: ContinuousClock.Instant, at now: ContinuousClock.Instant) -> AuthFailurePresentation {
        AuthFailurePresentation.make(
            failure: .signIn(.startFailed(.rateLimited(retryAt: seconds.map { arrival + .seconds($0) }))),
            steps: .deviceCode, providerName: "ChatGPT", now: now)
    }

    private func isLive(_ shown: AuthFailurePresentation) -> Bool {
        if case .retry(enabled: true, _) = shown.action { true } else { false }
    }

    @Test("Try again is dimmed until the named instant, and live from it")
    func untilTheInstant() {
        let start = shown(120, arrival: first, at: first)
        #expect(!isLive(start) && start.supporting == "You can try again in 2m 0s" && start.retryWindow == .waiting(remainingSeconds: 120))
        // Part of a second is a second still to wait.
        let near = shown(120, arrival: first, at: first + .milliseconds(118_500))
        #expect(!isLive(near) && near.supporting == "You can try again in 2s" && near.retryWindow == .waiting(remainingSeconds: 2))
        let open = shown(120, arrival: first, at: first + .seconds(120))
        #expect(isLive(open) && open.supporting == nil && open.retryWindow == .eligible)
    }

    @Test("A rate limit that names no instant can be tried again at once")
    func noInstant() {
        let shown = shown(nil, arrival: first, at: first)
        #expect(isLive(shown) && shown.supporting == nil && shown.retryWindow == .eligible)
    }

    @Test("Two rate limits of one wait, 65 seconds apart, each count down their own")
    func sameWaitTwice() {
        let second = first + .seconds(65)
        #expect(shown(300, arrival: second, at: second).supporting == "You can try again in 5m 0s")
        let whenTheFirstOpens = shown(300, arrival: second, at: first + .seconds(300))
        #expect(!isLive(whenTheFirstOpens) && whenTheFirstOpens.supporting == "You can try again in 1m 5s")
        #expect(!isLive(shown(300, arrival: second, at: second + .seconds(299))))
        #expect(isLive(shown(300, arrival: second, at: second + .seconds(300))))
    }

    @Test("A longer wait after one that ran out is waited whole")
    func longerAfterOver() {
        #expect(isLive(shown(60, arrival: first, at: first + .seconds(60))))
        let second = first + .seconds(65)
        let shown = shown(300, arrival: second, at: second)
        #expect(!isLive(shown) && shown.retryWindow == .waiting(remainingSeconds: 300))
    }

    @Test("A rate limit that comes during the wait of another takes its place, longer or shorter", arguments: [(600, 30, 330), (45, 10, nil)])
    func duringAWait(_ wait: Int, _ after: Int, _ leftAtFirstInstant: Int64?) {
        let second = first + .seconds(after)
        #expect(shown(wait, arrival: second, at: second).retryWindow == .waiting(remainingSeconds: Int64(wait)))
        // The first wait was 300 seconds from the first arrival.
        #expect(shown(wait, arrival: second, at: first + .seconds(300)).retryWindow
            == leftAtFirstInstant.map { .waiting(remainingSeconds: $0) } ?? .eligible)
    }
}
