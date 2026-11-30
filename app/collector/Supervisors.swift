import Foundation
import struct Kit.Provider
import QotaFolioCore

nonisolated struct PendingAttention: Equatable, Sendable {
    let epoch: UInt64
    let trigger: PollTrigger
}

@MainActor struct SupervisorHandle {
    let runID: UInt64
    let task: Task<Void, Never>
}

@MainActor extension AccountsStore {
    // MARK: - Supervisors

    func startSupervisors(
        _ ids: [AccountID],
        trigger: PollTrigger,
        runEpoch: UInt64
    ) {
        guard isActiveRun(runEpoch) else { return }
        // The one gate. Every supervisor in this app is born here, so this single guard is what
        // keeps a dark machine silent — including for the thermal, power, and calendar-day events
        // that keep arriving while the screens are asleep. `handleScreensDidWake` and
        // `handleSessionDidUnlock` restart them with an attention trigger, so the catch-up poll is
        // part of coming back rather than a separate mechanism.
        guard displayVisibility.isVisible else { return }

        for id in stableIDs(ids) {
            guard isEstablishedInEngine(id), isAccountPollable(id) else { continue }

            let attention: PendingAttention?
            if PollingPolicy.isAttention(trigger) {
                let newest = PendingAttention(epoch: mintEpoch(), trigger: trigger)
                pendingAttention[id] = newest
                attention = newest
            } else {
                attention = pendingAttention[id]
            }

            retireSupervisor(id)
            let runID = mintEpoch()
            let task = supervisorTask(
                id,
                consuming: attention,
                runID: runID,
                runEpoch: runEpoch
            )
            supervisors[id] = SupervisorHandle(runID: runID, task: task)
        }
    }

    /// Starts supervisors once the engine knows about the accounts, giving any manual refresh
    /// that arrived early its manual trigger rather than the operation's default.
    func admitSupervisors(
        _ defaultIDs: [AccountID],
        defaultTrigger: PollTrigger,
        runEpoch: UInt64
    ) {
        guard isActiveRun(runEpoch) else { return }

        let manualIDs = deferredManualAccounts.filter {
            isEstablishedInEngine($0) && isAccountPollable($0)
        }
        deferredManualAccounts.subtract(manualIDs)

        startSupervisors(
            defaultIDs.filter { !manualIDs.contains($0) },
            trigger: defaultTrigger,
            runEpoch: runEpoch
        )
        startSupervisors(stableIDs(manualIDs), trigger: .manual, runEpoch: runEpoch)
    }

    func isActiveRun(_ epoch: UInt64) -> Bool {
        isRunning && activeEpoch == epoch
    }

    /// Retires every live supervisor without ending the run. An in-flight request keeps its own
    /// cancellation path, and the App Nap lease keeps following that work, not this call.
    func retireAllSupervisors() {
        for id in stableIDs(supervisors.keys) {
            retireSupervisor(id)
        }
    }

    private func supervisorTask(
        _ id: AccountID,
        consuming attention: PendingAttention?,
        runID: UInt64,
        runEpoch: UInt64
    ) -> Task<Void, Never> {
        return Task { @MainActor [weak self] in
            defer { self?.supervisorDidExit(id: id, runID: runID) }
            var attentionToConsume = attention

            while let self, !Task.isCancelled, self.isActiveRun(runEpoch) {
                if let captured = attentionToConsume {
                    precondition(PollingPolicy.isAttention(captured.trigger))
                    await self.engine.poll(
                        id,
                        trigger: captured.trigger,
                        manualCycle: self.activeCycleID(covering: id),
                        activityRunEpoch: runEpoch
                    )
                    guard !Task.isCancelled, self.isActiveRun(runEpoch) else { return }
                    if self.pendingAttention[id]?.epoch == captured.epoch {
                        self.pendingAttention[id] = nil
                    }
                    attentionToConsume = nil
                    guard self.isAccountPollable(id) else { return }
                }

                guard self.isActiveRun(runEpoch),
                      let input = self.makeCadenceInput(id)
                else { return }
                let decision = AdaptiveCadence.decide(input)
                let deadline = self.clock.adding(decision.delay, to: self.clock.now())
                self.setNextAttempt(id, deadline)

                do {
                    try await self.clock.sleep(
                        until: deadline,
                        tolerance: decision.tolerance
                    )
                } catch {
                    return
                }
                guard !Task.isCancelled, self.isActiveRun(runEpoch) else { return }

                await self.engine.poll(
                    id,
                    trigger: .scheduled,
                    manualCycle: self.activeCycleID(covering: id),
                    activityRunEpoch: runEpoch
                )
                guard !Task.isCancelled,
                      self.isActiveRun(runEpoch),
                      self.isAccountPollable(id)
                else { return }
            }
        }
    }

    func retireSupervisor(_ id: AccountID) {
        guard let handle = supervisors.removeValue(forKey: id) else { return }
        handle.task.cancel()
    }

    private func supervisorDidExit(id: AccountID, runID: UInt64) {
        if supervisors[id]?.runID == runID {
            supervisors[id] = nil
        }
    }

    // MARK: - Cadence

    private func makeCadenceInput(_ id: AccountID) -> CadenceInput? {
        guard let config = knownConfigs[id] else { return nil }
        let report = lastReport[id]
        let now = clock.now()
        let floorRemaining = report?.lastRequestStartedAt.map {
            max(.zero, PollingPolicy.hardFloor - clock.duration(from: $0, to: now))
        } ?? .zero
        let backoffRemaining = report?.backoffUntil.map {
            max(.zero, clock.duration(from: now, to: $0))
        } ?? .zero
        let resetDuration = earliestReset(id).flatMap(durationUntilReset)

        return CadenceInput(
            provider: Provider(config.provider),
            isPanelVisible: isPanelVisible,
            timeSinceLastPanelOpen: lastPanelOpenAt.map {
                clock.duration(from: $0, to: now)
            },
            isLowPowerModeEnabled: isLowPowerModeEnabled,
            thermalPressure: thermalPressure,
            timeSinceLastRequestStart: report?.lastRequestStartedAt.map {
                clock.duration(from: $0, to: now)
            },
            cacheAge: report?.cachedAt.map {
                clock.duration(from: $0, to: now)
            },
            hardNotBefore: max(floorRemaining, backoffRemaining),
            consecutiveFailures: report?.consecutiveFailures ?? 0,
            timeUntilEarliestReset: resetDuration
        )
    }

    private func earliestReset(_ id: AccountID) -> Date? {
        guard let snapshot = snapshots[id] else { return nil }
        let now = clock.wallNow()
        // Every window the provider reported, not a fixed few: the next poll should be timed
        // to whichever quota comes back first, whichever window that turns out to be.
        return snapshot.readings
            .compactMap { $0.window.resetsAt }
            .filter { $0 > now }
            .min()
    }

    private func durationUntilReset(_ reset: Date) -> Duration? {
        let seconds = reset.timeIntervalSince(clock.wallNow())
        guard seconds.isFinite, seconds > 0 else { return nil }
        let maximumRelevant = PollingPolicy.cadenceCeiling.timeIntervalValue
        return .seconds(min(seconds, maximumRelevant))
    }

    private func setNextAttempt(_ id: AccountID, _ deadline: PollInstant) {
        pendingNextAttemptDeadline[id] = deadline
        publishStatus(for: id)
    }

    /// The one place the panel's per-account status is written, from the last report the engine
    /// sent and the deadline the cadence chose. An account with no next attempt shows none.
    func publishStatus(for id: AccountID) {
        guard let report = lastReport[id] else { return }
        pollStatus[id] = AccountPollStatus(
            phase: report.phase,
            isRefreshing: report.isRefreshing,
            lastAttemptAt: report.lastAttemptAt,
            lastSuccessAt: report.lastSuccessAt,
            nextAttemptAt: PollingPolicy.isPollable(report.phase)
                ? pendingNextAttemptDeadline[id].map { clock.wallDate(for: $0) }
                : nil
        )
    }
}
