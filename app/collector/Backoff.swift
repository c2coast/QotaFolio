import Foundation
import QotaFolioCore

extension UsagePollingEngine {
    // MARK: - Backoff

    /// A path transition from unsatisfied to satisfied is new evidence that the cause of the
    /// failure streak is gone, so it earns one attempt through the failure backoff.
    ///
    /// It earns exactly one. If that attempt also fails, the link was not really back, and every
    /// later restoration waits for the backoff like any other trigger. A success clears the streak
    /// and hands the account a fresh restoration credit.
    func canSpendNetworkRestore(
        _ trigger: PollTrigger,
        state: AccountState,
        now: PollInstant
    ) -> Bool {
        guard trigger == .networkRestored, !state.networkRestoreBypassSpent else { return false }
        guard let rateLimit = state.rateLimitBackoffUntil else { return true }
        return now >= rateLimit
    }

    /// Mirrors `PollingPolicy.failureBackoff` into the engine gate, so every failure — not only a
    /// 429 — is enforced against every trigger. Monotonic: an existing later deadline stands.
    func applyFailureBackoff(to state: inout AccountState) {
        let now = clock.now()
        let widened = PollingPolicy.failureBackoff(
            consecutiveFailures: state.consecutiveFailures
        )
        guard widened > .zero else { return }
        let floorRemaining = state.lastRequestStartedAt.map {
            max(.zero, PollingPolicy.hardFloor - clock.duration(from: $0, to: now))
        } ?? .zero
        let candidate = clock.adding(max(widened, floorRemaining), to: now)
        state.failureBackoffUntil = state.failureBackoffUntil.map {
            max($0, candidate)
        } ?? candidate
    }

    func applyRateLimit(
        _ retryAfter: Duration?,
        to state: inout AccountState
    ) {
        let now = clock.now()
        if let last = state.lastHeaderlessRateLimitAt,
           clock.duration(from: last, to: now) >= PollingPolicy.rateLimitCleanReset
        {
            state.rateLimitPenalty = nil
        }

        let base: Duration
        if let retryAfter, retryAfter > .zero {
            // Honor every positive server delay. Only the clock's representable future range can
            // shorten it; the hard floor and an already-later deadline can only extend the wait.
            base = PollingPolicy.representableDelay(retryAfter, from: now)
        } else {
            base = state.rateLimitPenalty ?? PollingPolicy.rateLimitFirstBackoff
            state.rateLimitPenalty = min(
                base * PollingPolicy.rateLimitEscalationNumerator
                    / PollingPolicy.rateLimitEscalationDenominator,
                PollingPolicy.rateLimitCap
            )
            state.lastHeaderlessRateLimitAt = now
        }

        let floorRemaining = state.lastRequestStartedAt.map {
            max(.zero, PollingPolicy.hardFloor - clock.duration(from: $0, to: now))
        } ?? .zero
        let candidate = clock.adding(max(base, floorRemaining), to: now)
        state.rateLimitBackoffUntil = state.rateLimitBackoffUntil.map {
            max($0, candidate)
        } ?? candidate
    }
}
