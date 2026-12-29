import Foundation
import struct Kit.Asking
import struct Kit.Provider
import QotaFolioModel

/// One account as its loop holds it: its configuration, its pace, how its last asking ended, and the one thing
/// it waits on, a timer or an asking.
nonisolated struct AccountLoop: Sendable {
    var config: AccountConfig
    var pace: AccountPace
    /// How the last asking of this sign-in ended: with a reading, or with the reason there is none. Nil until one
    /// has ended. Once the catalog says the sign-in itself has ended, it is that a sign-in is needed, until a new one.
    var last: Asking.Outcome?
    /// The sign-in the provider refused after one refresh. A 401 on it is not refreshed again: that would spend the
    /// person's rate limit proving the same thing.
    var refused: CredentialRevision?
    var timer: Task<Void, Never>?
    var asking: (trigger: PollTrigger, task: Task<Void, Never>)?

    init(_ config: AccountConfig) {
        self.config = config
        pace = AccountPace(provider: Provider(config.provider))
        if case .needsReauthentication = config.authorizationState { last = .noReading(.needsSignIn) }
    }

    /// Whether the app asks for the account at all: it is signed in, and its last asking did not leave it needing
    /// a sign-in or a repair.
    var isAsked: Bool {
        guard case .connected = config.authorizationState else { return false }
        return last != .noReading(.needsSignIn) && last != .noReading(.misconfigured)
    }

    /// Whether the account's numbers are its last asking's: it is signed in, and that asking brought a reading.
    var isRead: Bool {
        guard case .connected = config.authorizationState, case .reading = last else { return false }
        return true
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
        last = nil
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

    /// The asking's end, folded into the account and its pace, then handed to the store's record, which publishes
    /// what the card says once it is written.
    private func settle(_ id: AccountID, _ flight: Flight, trigger: PollTrigger, askedAt: Date, startedAt: PollInstant) {
        guard var loop = loops[id] else { return }
        let now = clock.now()
        let ending = Ending(flight.outcome)
        loop.asking = nil
        loop.pace.settled(ending.answer, at: now)
        loop.refused = ending.refused(after: loop.refused)
        if let outcome = ending.outcome {
            loop.last = outcome
            history?.record(id, Asking(account: .init(id), at: askedAt, trigger: .init(trigger), took: startedAt.duration(to: now),
                                       outcome: outcome), answer: flight.answer)
        }
        loops[id] = loop
        updateActivityLease()
        schedule(id)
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

/// What an asking's end does to the account: what its pace reads, and how the asking ended, which the account
/// remembers and the store keeps.
nonisolated struct Ending: Sendable {
    private(set) var answer = Answer.unchanged
    /// The reading, or the reason there is none. Nil for an account removed while it was asked: nothing is kept.
    private(set) var outcome: Asking.Outcome?
    private var refusal: (rejects: Bool, revision: CredentialRevision?) = (false, nil)

    init(_ flight: FlightOutcome) {
        switch flight {
        case .success(let reading, _):
            (answer, outcome) = (.reading(resets: reading.limits.compactMap(\.resets)), .reading(reading))
            refusal = (true, nil)
        case .providerFailure(.rateLimited(let retryAfter), _):
            (answer, outcome) = (.refused(retryAfter: retryAfter), .noReading(.rateLimited))
        case .providerFailure(.temporarilyUnavailable, _), .vaultFailure(.temporarilyUnavailable, _), .temporaryFailure:
            (answer, outcome) = (.failed, .noReading(.unavailable))
        case .vaultFailure(.credentialStoreInProgress, _):
            assertionFailure("credentialStoreInProgress is unreachable from an asking")
            (answer, outcome) = (.failed, .noReading(.unavailable))
        case .providerFailure(.invalidPayload, _):
            (answer, outcome) = (.failed, .noReading(.unreadableAnswer))
        case .vaultFailure(.storageTemporarilyUnavailable, _):
            (answer, outcome) = (.failed, .noReading(.keychainUnavailable))
        case .vaultFailure(.credentialCorrupt, _):
            (answer, outcome) = (.failed, .noReading(.signInUnreadable))
        case .authorizationRejected(let revision, _):
            (answer, outcome) = (.failed, .noReading(.signInRefused))
            refusal = (true, revision)
        case .providerFailure(.unauthorized, _):
            preconditionFailure("a 401 takes the asking's one refresh, and ends as authorizationRejected")
        case .providerFailure(.configuration, _), .vaultFailure(.credentialUnavailable, _), .vaultFailure(.providerMismatch, _):
            outcome = .noReading(.misconfigured)
        case .vaultFailure(.reauthenticationRequired, _):
            // The asking found out first, but what the account is stays the catalog's, and the vault told it. No
            // reconcile follows by itself: the store is told at launch, after a removal, after a finished sign-in and
            // after a duplicate is dropped. Until the next of them, this outcome alone keeps the account from being asked.
            outcome = .noReading(.needsSignIn)
        case .vaultFailure(.accountRemoved, _):
            break
        }
    }

    /// The refused sign-in after this end: cleared by a reading, set by a second 401, and otherwise kept.
    func refused(after before: CredentialRevision?) -> CredentialRevision? {
        refusal.rejects ? refusal.revision : before
    }
}
