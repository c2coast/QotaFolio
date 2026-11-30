import Foundation
import QotaFolioCore

actor UsagePollingEngine: UsagePollingEngineDriving {
    let clock: any PollClock
    let vault: any TokenVault
    private let providers: [AccountProvider: any ProductionUsageProvider]
    weak var reporter: (any PollReporting)?
    var states: [AccountID: AccountState] = [:]
    /// Shut for the duration of a stop, so a supervisor that was already suspended inside `poll`
    /// cannot commit a fresh request behind the stop's back. Reopened when the stop returns,
    /// because the only way back to polling is a `start` that re-establishes every account.
    private var isStopping = false
    private var nextFlightID: UInt64 = 0

    init(
        clock: any PollClock,
        vault: any TokenVault,
        providers: [AccountProvider: any ProductionUsageProvider]
    ) {
        self.clock = clock
        self.vault = vault
        self.providers = providers
    }

    func attach(_ reporter: any PollReporting) async {
        self.reporter = reporter
    }

    func reprojectRateLimitWallDates() async {
        guard !isStopping else { return }
        for id in stableIDs() {
            guard !isStopping,
                  var state = states[id],
                  case .stale(.rateLimited(retryAt: _)) = state.phase,
                  let backoffUntil = state.backoffUntil,
                  clock.now() < backoffUntil
            else { continue }

            state.phase = .stale(
                .rateLimited(retryAt: clock.wallDate(for: backoffUntil))
            )
            states[id] = state
            await reporter?.receive(
                report(state, isRefreshing: false, snapshot: .unchanged)
            )
        }
    }

    func poll(
        _ id: AccountID,
        trigger: PollTrigger,
        manualCycle: UInt64?
    ) async {
        await performPoll(
            id,
            trigger: trigger,
            manualCycle: manualCycle,
            activityRunEpoch: nil
        )
    }

    func poll(
        _ id: AccountID,
        trigger: PollTrigger,
        manualCycle: UInt64?,
        activityRunEpoch: UInt64
    ) async {
        await performPoll(
            id,
            trigger: trigger,
            manualCycle: manualCycle,
            activityRunEpoch: activityRunEpoch
        )
    }

    private func performPoll(
        _ id: AccountID,
        trigger: PollTrigger,
        manualCycle: UInt64?,
        activityRunEpoch: UInt64?
    ) async {
        guard !Task.isCancelled, !isStopping else { return }
        guard var state = states[id] else { return }
        guard PollingPolicy.isPollable(state.phase) else {
            await acknowledgeManualIfCurrent(id, cycle: manualCycle)
            return
        }

        // An account has at most one flight, and the flight's own task publishes its settlement.
        // A second caller joins that task rather than starting a rival request.
        //
        // `joinFlight` and not `await flight.task.value`: a bare join neither throws on the
        // joiner's cancellation nor returns early, so a retired supervisor would stay parked
        // here until somebody else's request finished. The flight is left alone — the caller
        // who owns it still wants its answer.
        // `try?` because a flight that cannot fail leaves `CancellationError` as the only thing
        // this can throw, and leaving is exactly what was asked for.
        if let flight = state.inFlight {
            try? await joinFlight(flight.task)
            await acknowledgeManualIfCurrent(id, cycle: manualCycle)
            return
        }

        let now = clock.now()
        let provider: any ProductionUsageProvider
        let spendsNetworkRestore: Bool
        switch admission(for: state, trigger: trigger, now: now) {
        case .start(let admitted, let spends):
            provider = admitted
            spendsNetworkRestore = spends
        case .refuse:
            await acknowledgeManualIfCurrent(id, cycle: manualCycle)
            return
        case .misconfigured:
            state.phase = .configurationFailure
            states[id] = state
            await reporter?.receive(
                report(state, isRefreshing: false, snapshot: .unchanged)
            )
            await acknowledgeManualIfCurrent(id, cycle: manualCycle)
            return
        }

        // Spend the restoration only here, where a request is actually committed. A poll refused by
        // the hard floor or the soft TTL costs nothing and must not consume the account's one shot.
        if spendsNetworkRestore {
            state.networkRestoreBypassSpent = true
        }
        state.lastRequestStartedAt = now

        let flightID = mintFlightID()
        let key = FlightKey(account: id, flight: flightID)
        let activity = activityRunEpoch.map {
            PollingActivityIdentity(
                accountID: id,
                runEpoch: $0,
                flightID: flightID,
                trigger: trigger
            )
        }
        let activityReporter = reporter
        let requestTask = Task(priority: PollingPolicy.priority(for: trigger)) { [weak activityReporter] in
            if let activity {
                await activityReporter?.pollingActivityDidBegin(activity)
            }
            await self.runFlight(key, provider: provider, trigger: trigger)
            if let activity {
                await activityReporter?.pollingActivityDidEnd(activity)
            }
        }
        let timeoutDeadline = clock.adding(PollingPolicy.usageFlightTimeout, to: now)
        let timeoutTask = Task { [weak self, clock] in
            do {
                try await clock.sleep(until: timeoutDeadline, tolerance: .seconds(1))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await self?.flightTimedOut(key)
        }

        state.inFlight = FlightHandle(
            id: flightID,
            task: requestTask,
            timeoutTask: timeoutTask,
            trigger: trigger,
            askedAt: clock.wallNow(),
            startedAt: now,
            latestGETStartedAt: nil,
            answer: nil,
            isSettled: false
        )
        states[id] = state

        // The same escapable join for the flight this supervisor started. Leaving does not
        // abandon the request: `runFlight` owns the settlement, the timeout and the report, and
        // all three happen whether or not anybody is still waiting here.
        try? await joinFlight(requestTask)
        await acknowledgeManualIfCurrent(id, cycle: manualCycle)
    }

    private enum PollAdmission {
        case start(provider: any ProductionUsageProvider, spendsNetworkRestore: Bool)
        case refuse
        case misconfigured
    }

    /// Whether this trigger, at this instant, becomes a request. Every refusal is silent and
    /// costs the account nothing — in particular it never spends the network-restoration credit,
    /// which belongs to a request that actually leaves.
    private func admission(
        for state: AccountState,
        trigger: PollTrigger,
        now: PollInstant
    ) -> PollAdmission {
        let isBackedOff = state.backoffUntil.map { now < $0 } ?? false
        let spendsNetworkRestore = isBackedOff
            && canSpendNetworkRestore(trigger, state: state, now: now)
        if isBackedOff, !spendsNetworkRestore { return .refuse }

        if let lastStart = state.lastRequestStartedAt,
           clock.duration(from: lastStart, to: now) < PollingPolicy.hardFloor
        {
            return .refuse
        }

        if !PollingPolicy.isAttention(trigger),
           let cachedAt = state.cache?.at,
           clock.duration(from: cachedAt, to: now) < PollingPolicy.softTTL(state.config.provider)
        {
            return .refuse
        }

        guard let provider = providers[state.config.provider],
              provider.provider == state.config.provider
        else {
            return .misconfigured
        }
        return .start(provider: provider, spendsNetworkRestore: spendsNetworkRestore)
    }

    func upsert(_ accounts: [AccountConfig], epochs: [AccountID: UInt64]) async {
        for account in accounts {
            guard let epoch = epochs[account.id] else { continue }

            if var existing = states[account.id] {
                existing.config = account
                existing.epoch = epoch
                states[account.id] = existing
                continue
            }

            let phase: AccountPollPhase
            if case .needsReauthentication = account.authorizationState {
                phase = .suspendedForReauthentication
            } else {
                phase = .waitingForFirstSnapshot
            }

            let state = AccountState(config: account, epoch: epoch, phase: phase)
            states[account.id] = state
            await reporter?.receive(
                report(state, isRefreshing: false, snapshot: .unchanged)
            )
        }
    }

    func suspend(_ id: AccountID, epoch: UInt64) async {
        guard var state = states[id] else { return }

        state.epoch = epoch
        retireFlight(in: &state)
        state.phase = .suspendedForReauthentication
        states[id] = state
        await reporter?.receive(
            report(state, isRefreshing: false, snapshot: .unchanged)
        )
    }

    func resetLineage(_ id: AccountID, revision: CredentialRevision, epoch: UInt64) async {
        guard var state = states[id] else { return }

        retireFlight(in: &state)
        let reset = AccountState.recreatedForLineageReset(
            from: state,
            epoch: epoch,
            lineageRevision: revision
        )
        states[id] = reset
        await reporter?.receive(
            report(reset, isRefreshing: false, snapshot: .cleared)
        )
    }

    func remove(_ id: AccountID) async {
        guard var state = states[id] else { return }
        retireFlight(in: &state)
        states[id] = nil
    }

    func stopAll() async {
        isStopping = true
        defer { isStopping = false }

        for id in stableIDs() {
            guard var state = states[id] else { continue }
            retireFlight(in: &state)
            states[id] = state
        }
        for id in stableIDs() {
            guard let state = states[id] else { continue }
            await reporter?.receive(
                report(state, isRefreshing: false, snapshot: .unchanged)
            )
        }
    }

    // MARK: - State access

    func recordAnswer(_ key: FlightKey, _ answer: Data?) {
        guard let answer, var state = currentState(key), var flight = state.inFlight else { return }
        flight.answer = answer
        state.inFlight = flight
        states[key.account] = state
    }

    func recordGETStart(_ key: FlightKey, attemptedAt: Date) {
        guard var state = currentState(key),
              var flight = state.inFlight
        else { return }
        flight.latestGETStartedAt = attemptedAt
        state.inFlight = flight
        states[key.account] = state
    }

    func clearRejectedRevisionIfSuperseded(_ key: FlightKey, revision: CredentialRevision) {
        guard var state = currentState(key) else { return }
        if let rejected = state.authorizationRejectedRevision, rejected != revision {
            state.authorizationRejectedRevision = nil
            states[key.account] = state
        }
    }

    func currentState(_ key: FlightKey) -> AccountState? {
        guard let state = states[key.account], state.inFlight?.id == key.flight else {
            return nil
        }
        return state
    }

    func currentFlight(_ key: FlightKey) -> FlightHandle? {
        currentState(key)?.inFlight
    }

    func isCurrent(_ key: FlightKey) -> Bool {
        currentState(key) != nil
    }

    private func stableIDs() -> [AccountID] {
        states.keys.sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
    }

    private func mintFlightID() -> UInt64 {
        precondition(nextFlightID != .max, "polling flight ID exhausted")
        nextFlightID += 1
        return nextFlightID
    }

    /// Tells the store this account's part of a manual refresh is over, if this supervisor is
    /// still the one entitled to say so.
    ///
    /// `Task.isCancelled` reads the *supervisor's* task, and dropping the acknowledgement when it
    /// is cancelled is deliberate, not an oversight. A retired supervisor does not speak for the
    /// cycle, because retirement does not mean the same thing every time: a supervisor retired as
    /// `.replaced` is succeeded at once by one that inherits the same cycle and will settle it,
    /// and a supervisor that acknowledged on its way out would end the cycle — stopping the
    /// spinner and re-arming Refresh All — while the refresh it announced was still running.
    ///
    /// So what a retirement means is the store's to decide, at the site that performs it, where
    /// the reason is known. Every reason that drops a supervisor without a successor settles the
    /// cycle there: `.removed`, `.suspended`, `.stopped`, `.lineageReset` and `.displayDark`.
    private func acknowledgeManualIfCurrent(_ id: AccountID, cycle: UInt64?) async {
        guard !Task.isCancelled, let cycle else { return }
        await reporter?.manualParticipantSettled(id, cycle: cycle)
    }

    func report(
        _ state: AccountState,
        isRefreshing: Bool,
        snapshot: SnapshotDisposition,
        asking: PollAsking? = nil
    ) -> PollReport {
        PollReport(
            accountID: state.config.id,
            epoch: state.epoch,
            phase: state.phase,
            isRefreshing: isRefreshing,
            lastAttemptAt: state.lastAttemptAt,
            lastSuccessAt: state.lastSuccessAt,
            snapshot: snapshot,
            lastRequestStartedAt: state.lastRequestStartedAt,
            cachedAt: state.cache?.at,
            backoffUntil: state.backoffUntil,
            consecutiveFailures: state.consecutiveFailures,
            asking: asking
        )
    }
}
