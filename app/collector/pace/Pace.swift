import Foundation
import Kit

// When an account is next asked, and why: the one authority over every asking the Collector makes.
//
// The pace is pure. It reads one account's own state, the world every account shares, and the time, and says
// when the account is next due. The account's loop waits for that time and asks, with no gate of its own: a
// second gate that differed from this one by a rounding would leave the loop spinning at one instant. What an
// asking does to the account is folded back in here too, so a tool can play report times through the code the
// app runs. Nothing here reads a clock or the Mac; this folder compiles with Foundation and Kit alone.
//
// Three things make an account due. The cadence, `AdaptiveCadence`, while a display is lit: every 3 minutes with
// the panel open, and as seldom as every 30 minutes when it has stayed shut. An asking somebody asked for,
// such as an opened panel or a pressed Refresh, at once when the gates let it through. And a
// session's report of work: a marked account is due once its newest reading is 180 seconds old, lit or dark.

/// What the pace knows of one account.
nonisolated struct AccountPace: Equatable, Sendable {
    let provider: Provider
    /// When the newest reading came, by the poll clock. Unknown until this run reads one.
    var readAt: PollInstant?
    /// When the last asking began.
    var askedAt: PollInstant?
    /// When the newest reading's limits reset, by the wall.
    var resets: [Date] = []
    /// How many askings in a row failed, and the wait the streak has earned.
    var failures = 0
    var failedUntil: PollInstant?
    /// Whether the streak has spent its one asking through that wait on a network that came back.
    var restoreSpent = false
    /// The wait a refusal asked for, or earned when it named none. A network that comes back never shortens it.
    var refusedUntil: PollInstant?
    /// The wait the next refusal that names none earns, and when the last such refusal came.
    var refusalPenalty: Duration?
    var bareRefusalAt: PollInstant?
    /// When a session first reported work on the account since its last asking began.
    var markedAt: PollInstant?
    /// An asking somebody asked for now, until the next decision asks it or drops it.
    var pending: PollTrigger?

    init(provider: Provider) {
        self.provider = provider
    }

    /// The end of every wait the account is under.
    var backoffUntil: PollInstant? {
        [refusedUntil, failedUntil].compactMap { $0 }.max()
    }
}

/// What every account shares: the panel, the displays, the Mac's sleep, its power and its heat.
nonisolated struct World: Equatable, Sendable {
    var isPanelVisible = false
    var panelOpenedAt: PollInstant?
    /// The displays sleep or the session is locked, so nobody can glance at a number.
    var isDark = false
    /// The Mac sleeps, or woke too lately for its network to be back.
    var isAsleep = false
    var isLowPowerMode = false
    var thermalPressure = ThermalPressure.nominal
}

/// When an account is next asked, why, and how much later the Mac may wake for it.
nonisolated struct Due: Equatable, Sendable {
    let at: PollInstant
    let trigger: PollTrigger
    let tolerance: Duration
}

/// What an asking came to, as the pace reads it.
nonisolated enum Answer: Equatable, Sendable {
    /// A reading, whose limits reset at these times.
    case reading(resets: [Date])
    /// The provider refused to answer, and named a wait or none.
    case refused(retryAfter: Duration?)
    /// A failure, which lengthens the streak.
    case failed
    /// An end that changes no wait.
    case unchanged
}

nonisolated extension AccountPace {
    /// When the account is next due, and why. Nil while nothing is due until something changes.
    ///
    /// A pending asking is due now when the gates let it through, and is dropped otherwise: a Refresh
    /// pressed during a refusal's wait is not kept for the wait's end. While the Mac sleeps nothing is due; while the displays are dark only a marked account is.
    mutating func next(in world: World, at now: PollInstant, wall: Date) -> Due? {
        let asked = pending
        pending = nil
        guard !world.isAsleep else { return nil }
        if let asked, !world.isDark, admits(asked, at: now) {
            return Due(at: now, trigger: asked, tolerance: .zero)
        }
        let worked = worked()
        guard !world.isDark else { return worked }
        let paced = paced(in: world, at: now, wall: wall)
        guard let worked, worked.at <= paced.at else { return paced }
        return worked
    }

    /// Marks the account at work, and says whether that changed it. The first report since the last asking
    /// holds: the account is due from then.
    mutating func mark(at now: PollInstant) -> Bool {
        guard markedAt == nil else { return false }
        markedAt = now
        return true
    }

    /// The account as an asking for `due` begins: the floor starts, the mark and the pending asking are spent,
    /// and a network that came back spends its pass when it opens a failure's wait.
    mutating func asked(_ due: Due, at now: PollInstant) {
        if let until = backoffUntil, now < until, restores(due.trigger, at: now) {
            restoreSpent = true
        }
        askedAt = now
        markedAt = nil
        pending = nil
    }

    /// The account as its asking ends at `now` with `answer`.
    mutating func settled(_ answer: Answer, at now: PollInstant) {
        switch answer {
        case .reading(let resets):
            (readAt, self.resets) = (now, resets)
            (failures, failedUntil, restoreSpent) = (0, nil, false)
        case .refused(let retryAfter):
            refuse(retryAfter, at: now)
        case .failed:
            failures += 1
            let wait = now.adding(max(PollingPolicy.failureBackoff(consecutiveFailures: failures), floorLeft(at: now)))
            failedUntil = max(failedUntil ?? wait, wait)
        case .unchanged:
            break
        }
    }

    /// The account once its sign-in is replaced. What this sign-in earned leaves with it. What the provider holds
    /// against the Mac stays: the floor and a refusal's wait. So does the work reported on it.
    mutating func reconnected() {
        (readAt, resets) = (nil, [])
        (failures, failedUntil, restoreSpent) = (0, nil, false)
    }

    /// Whether an asking asked for now may leave: never within the floor of the last asking, never during a wait
    /// unless a network that came back spends its pass, and never while the newest reading is fresh unless
    /// somebody turned to the numbers.
    private func admits(_ trigger: PollTrigger, at now: PollInstant) -> Bool {
        if let askedAt, now < askedAt.adding(PollingPolicy.hardFloor) { return false }
        if let until = backoffUntil, now < until, !restores(trigger, at: now) { return false }
        if !trigger.isAttention, let readAt, now < readAt.adding(provider.pace.fresh) { return false }
        return true
    }

    /// Whether this asking passes a failure's wait: a network that came back is new evidence that the failure's
    /// cause is gone, once a streak. A refusal's wait is the provider's own, and nothing passes it.
    private func restores(_ trigger: PollTrigger, at now: PollInstant) -> Bool {
        trigger == .networkRestored && !restoreSpent && refusedUntil.map { now >= $0 } ?? true
    }

    /// The cadence, as `AdaptiveCadence` decides it from the account and the world.
    private func paced(in world: World, at now: PollInstant, wall: Date) -> Due {
        let since = { (then: PollInstant) in then.duration(to: now) }
        let waitLeft = backoffUntil.map { max(.zero, now.duration(to: $0)) } ?? .zero
        let decision = AdaptiveCadence.decide(CadenceInput(
            provider: provider, isPanelVisible: world.isPanelVisible, timeSinceLastPanelOpen: world.panelOpenedAt.map(since),
            isLowPowerModeEnabled: world.isLowPowerMode, thermalPressure: world.thermalPressure,
            timeSinceLastRequestStart: askedAt.map(since), cacheAge: readAt.map(since),
            hardNotBefore: max(floorLeft(at: now), waitLeft), consecutiveFailures: failures,
            timeUntilEarliestReset: untilReset(wall)))
        return Due(at: now.adding(decision.delay), trigger: .scheduled, tolerance: decision.tolerance)
    }

    /// When a marked account is due: once work was reported, its newest reading is 180 seconds old and no fresher
    /// than its provider allows, its last asking is 180 seconds old, and every wait is over.
    private func worked() -> Due? {
        guard let markedAt else { return nil }
        let at = [markedAt,
                  readAt?.adding(max(PollingPolicy.workAge, provider.pace.fresh)),
                  askedAt?.adding(PollingPolicy.hardFloor),
                  backoffUntil].compactMap { $0 }.max() ?? markedAt
        return Due(at: at, trigger: .work, tolerance: PollingPolicy.workTolerance)
    }

    /// The time until the first limit ahead resets, at most the cadence's ceiling.
    private func untilReset(_ wall: Date) -> Duration? {
        guard let reset = resets.filter({ $0 > wall }).min() else { return nil }
        return .seconds(min(reset.timeIntervalSince(wall), PollingPolicy.cadenceCeiling.timeIntervalValue))
    }

    /// What is left of the floor after the last asking.
    private func floorLeft(at now: PollInstant) -> Duration {
        askedAt.map { max(.zero, PollingPolicy.hardFloor - $0.duration(to: now)) } ?? .zero
    }

    /// The wait after a refusal: the time the provider named, or one that grows by half at each refusal that
    /// names none and starts again after an hour without one. Never shorter than the floor, never shortening a
    /// later wait.
    private mutating func refuse(_ retryAfter: Duration?, at now: PollInstant) {
        if let bareRefusalAt, bareRefusalAt.duration(to: now) >= PollingPolicy.rateLimitCleanReset {
            refusalPenalty = nil
        }
        let wait: Duration
        if let retryAfter, retryAfter > .zero {
            wait = PollingPolicy.representableDelay(retryAfter, from: now)
        } else {
            wait = refusalPenalty ?? PollingPolicy.rateLimitFirstBackoff
            refusalPenalty = min(wait * PollingPolicy.rateLimitEscalationNumerator / PollingPolicy.rateLimitEscalationDenominator,
                                 PollingPolicy.rateLimitCap)
            bareRefusalAt = now
        }
        let until = now.adding(max(wait, floorLeft(at: now)))
        refusedUntil = max(refusedUntil ?? until, until)
    }
}
