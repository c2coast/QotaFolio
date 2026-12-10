import Foundation
import QotaFolioCore
import struct Kit.Asking
import struct Kit.Provider
import struct Kit.SentReading

/// One account as its loop holds it: its configuration, its pace, how its last asking left it, and the one thing
/// it waits on, a timer or an asking.
nonisolated struct AccountLoop: Sendable {
    var config: AccountConfig
    var pace: AccountPace
    /// How the account's last asking left it, as the panel shows it.
    var phase: AccountPollPhase
    /// The sign-in the provider refused after one refresh. A 401 on it is not refreshed again: that would spend the
    /// person's rate limit proving the same thing.
    var refused: CredentialRevision?
    var timer: Task<Void, Never>?
    var asking: (trigger: PollTrigger, task: Task<Void, Never>)?

    init(_ config: AccountConfig) {
        self.config = config
        pace = AccountPace(provider: Provider(config.provider))
        if case .needsReauthentication = config.authorizationState {
            phase = .suspendedForReauthentication
        } else {
            phase = .waitingForFirstSnapshot
        }
    }

    /// Whether the app asks for the account at all: it is signed in, and its last asking did not leave it needing
    /// a sign-in or a repair.
    var isAsked: Bool {
        guard case .connected = config.authorizationState else { return false }
        switch phase {
        case .waitingForFirstSnapshot, .current, .stale: return true
        case .suspendedForReauthentication, .configurationFailure: return false
        }
    }

    mutating func cancel() {
        timer?.cancel()
        asking?.task.cancel()
        (timer, asking) = (nil, nil)
    }

    /// The account once its sign-in is replaced: its pace starts afresh, and nothing of the old sign-in's standing
    /// is kept.
    mutating func reconnected() {
        pace.reconnected()
        phase = .waitingForFirstSnapshot
        refused = nil
    }
}

@MainActor extension AccountsStore {
    /// Somebody asks for the account now.
    func attend(_ id: AccountID, _ trigger: PollTrigger) {
        guard loops[id]?.isAsked == true else { return }
        loops[id]?.pace.pending = trigger
        schedule(id)
    }

    func attendAll(_ trigger: PollTrigger) {
        for id in sorted(loops.keys) { attend(id, trigger) }
    }

    func scheduleAll() {
        for id in sorted(loops.keys) { schedule(id) }
    }

    /// The account's loop decides: an asking due now begins, and a later one sets the account's timer. An account
    /// with an asking in the air decides when the asking ends.
    func schedule(_ id: AccountID) {
        guard var loop = loops[id], loop.asking == nil else { return }
        loop.timer?.cancel()
        loop.timer = nil
        let now = clock.now()
        let due = loop.isAsked ? loop.pace.next(in: world, at: now, wall: clock.wallNow()) : nil
        loops[id] = loop
        if let due, due.at <= now {
            return ask(id, due)
        }
        settleManualParticipant(id)
        guard let due else { return }
        let clock = clock
        loops[id]?.timer = Task { [weak self] in
            do {
                try await clock.sleep(until: due.at, tolerance: due.tolerance)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            self.loops[id]?.timer = nil
            self.ask(id, due)
        }
    }

    /// An asking begins. The pace spends the mark and starts the floor, and the asking runs to its end or to its
    /// ceiling. Its end is folded in by `settle`, unless the asking was cancelled.
    private func ask(_ id: AccountID, _ due: Due) {
        guard var loop = loops[id] else { return }
        let (startedAt, askedAt) = (clock.now(), clock.wallNow())
        loop.pace.asked(due, at: startedAt)
        let (asker, config, refused) = (asker, loop.config, loop.refused)
        let task = Task { [weak self] in
            let flight = await asker.ask(config, for: due.trigger, refused: refused,
                                         until: startedAt.adding(PollingPolicy.usageFlightTimeout))
            guard !Task.isCancelled, let self else { return }
            self.settle(id, flight, trigger: due.trigger, askedAt: askedAt, startedAt: startedAt)
        }
        loop.asking = (due.trigger, task)
        loops[id] = loop
        updateActivityLease()
    }

    /// The asking's end, folded into the account: its pace, its phase and its card, then the store's record.
    private func settle(_ id: AccountID, _ flight: Flight, trigger: PollTrigger, askedAt: Date, startedAt: PollInstant) {
        guard var loop = loops[id] else { return }
        let now = clock.now()
        let ending = Ending(flight.outcome)
        loop.asking = nil
        loop.pace.settled(ending.answer, at: now)
        loop.refused = ending.refused(after: loop.refused)
        if case .stale(.rateLimited) = ending.phase {
            loop.phase = .stale(.rateLimited(retryAt: loop.pace.backoffUntil.map(clock.wallDate(for:))))
        } else if let phase = ending.phase {
            loop.phase = phase
        }
        loops[id] = loop

        if let reading = ending.reading {
            adopt(UsageSnapshot(reading, provider: loop.config.provider), for: id)
        }
        if ending.isKept, let kept = Asking(account: id, at: askedAt, trigger: trigger, took: startedAt.duration(to: now),
                                            reading: ending.reading, phase: loop.phase) {
            history?.record(id, kept, answer: flight.answer)
        }
        publish(id)
        updateActivityLease()
        schedule(id)
    }

    /// The account's newest number, on its card and in its pace. Only a changed snapshot is published, to spare the
    /// panel a redraw it does not need; the asking that brought it is recorded either way.
    func adopt(_ snapshot: UsageSnapshot, for id: AccountID) {
        loops[id]?.pace.resets = snapshot.readings.compactMap(\.window.resetsAt)
        if snapshots[id] != snapshot { snapshots[id] = snapshot }
    }

    /// The account's status on the panel: its phase, which is all the panel reads of it. The old tree's status
    /// carries four more fields that nothing reads, and they are left empty.
    func publish(_ id: AccountID) {
        let status = loops[id].map {
            AccountPollStatus(phase: $0.phase, isRefreshing: false, lastAttemptAt: nil, lastSuccessAt: nil, nextAttemptAt: nil)
        }
        if pollStatus[id] != status { pollStatus[id] = status }
    }

    /// What the process tells macOS. While an asking is in the air, or a session's work waits for one, the lease is
    /// held; it claims that somebody waits when an attention or a mark is behind it. A marked account's timer must
    /// fire on time with the panel shut, and only a user-initiated activity keeps a process out of App Nap, whose
    /// throttling would stretch the wait.
    func updateActivityLease() {
        let flying = loops.values.compactMap { $0.asking?.trigger }
        let marked = loops.values.contains { $0.isAsked && $0.pace.markedAt != nil }
        guard isRunning, !world.isAsleep, pathSatisfied != false, marked || !flying.isEmpty else {
            return activityLease.end()
        }
        activityLease.begin(reason: "usage asking", isUserInitiated: marked || flying.contains(where: \.userIsWaiting))
    }
}

/// What an asking's end does to the account: what its pace reads, the phase it leaves, the reading it brought, and
/// whether the store keeps the asking.
nonisolated struct Ending: Sendable {
    var answer = Answer.unchanged
    /// The phase the account is left in; nil when the end leaves it as it was.
    var phase: AccountPollPhase?
    var reading: SentReading?
    var isKept = true
    private var refusal: (rejects: Bool, revision: CredentialRevision?) = (false, nil)

    init(_ outcome: FlightOutcome) {
        switch outcome {
        case .success(let reading, _):
            (answer, phase, self.reading) = (.reading(resets: reading.limits.compactMap(\.resets)), .current, reading)
            refusal = (true, nil)
        case .providerFailure(.rateLimited(let retryAfter), _):
            (answer, phase) = (.refused(retryAfter: retryAfter), .stale(.rateLimited(retryAt: nil)))
        case .providerFailure(.temporarilyUnavailable, _), .vaultFailure(.temporarilyUnavailable, _), .temporaryFailure:
            (answer, phase) = (.failed, .stale(.temporarilyUnavailable))
        case .vaultFailure(.credentialStoreInProgress, _):
            assertionFailure("credentialStoreInProgress is unreachable from an asking")
            (answer, phase) = (.failed, .stale(.temporarilyUnavailable))
        case .providerFailure(.invalidPayload, _):
            (answer, phase) = (.failed, .stale(.invalidPayload))
        case .vaultFailure(.storageTemporarilyUnavailable, _):
            (answer, phase) = (.failed, .stale(.storageTemporarilyUnavailable))
        case .vaultFailure(.credentialCorrupt, _):
            (answer, phase) = (.failed, .stale(.credentialUnreadable))
        case .authorizationRejected(let revision, _):
            (answer, phase) = (.failed, .stale(.authorizationRejectedAfterRefresh))
            refusal = (true, revision)
        case .providerFailure(.unauthorized, _):
            preconditionFailure("a 401 takes the asking's one refresh, and ends as authorizationRejected")
        case .providerFailure(.configuration, _), .vaultFailure(.credentialUnavailable, _), .vaultFailure(.providerMismatch, _):
            phase = .configurationFailure
        case .vaultFailure(.reauthenticationRequired, _):
            // The asking found out first, but what the account is stays the catalog's: the vault told it, and the
            // reconcile that follows suspends the account. Until then it is not asked.
            phase = .suspendedForReauthentication
        case .vaultFailure(.accountRemoved, _):
            isKept = false
        }
    }

    /// The refused sign-in after this end: cleared by a reading, set by a second 401, and otherwise kept.
    func refused(after before: CredentialRevision?) -> CredentialRevision? {
        refusal.rejects ? refusal.revision : before
    }
}
