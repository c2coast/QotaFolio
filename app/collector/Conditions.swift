import Foundation
import QotaFolioCore

nonisolated struct PollingSystemConditions: Equatable, Sendable {
    let isLowPowerModeEnabled: Bool
    let thermalPressure: ThermalPressure
}

/// Whether any display can currently show the status strip.
///
/// The strip is the product, so a closed panel is not "invisible" — the number still has to be
/// right when the user glances up. Asleep screens and a locked session are different: nobody can
/// glance at anything, and every poll, presentation rebuild, and status-item image swap in that
/// state is spent on a screen that shows none of it.
nonisolated struct DisplayVisibility: Equatable, Sendable {
    var areScreensAsleep: Bool
    var isSessionLocked: Bool

    var isVisible: Bool {
        !areScreensAsleep && !isSessionLocked
    }
}

@MainActor extension AccountsStore {
    func tearDownObservers() {
        for task in observerTasks {
            task.cancel()
        }
        observerTasks.removeAll()
        pendingWake?.cancel()
        pendingWake = nil

        let monitor = pathMonitor
        pathMonitor = nil
        monitor?.cancel()
        pathSatisfied = nil
    }

    func handleSleep(runEpoch: UInt64) {
        guard isActiveRun(runEpoch) else { return }
        pendingWake?.cancel()
        pendingWake = nil
        isSystemSleeping = true
        updateActivityLease()
    }

    func handleWake(runEpoch: UInt64) {
        guard isActiveRun(runEpoch) else { return }
        isSystemSleeping = false
        updateActivityLease()
        scheduleAttention(.wake, runEpoch: runEpoch)
    }

    func handleScreensDidSleep(runEpoch: UInt64) {
        setDisplayVisibility(runEpoch: runEpoch) { $0.areScreensAsleep = true }
    }

    func handleScreensDidWake(runEpoch: UInt64) {
        setDisplayVisibility(runEpoch: runEpoch) { $0.areScreensAsleep = false }
    }

    func handleSessionDidLock(runEpoch: UInt64) {
        setDisplayVisibility(runEpoch: runEpoch) { $0.isSessionLocked = true }
    }

    func handleSessionDidUnlock(runEpoch: UInt64) {
        setDisplayVisibility(runEpoch: runEpoch) { $0.isSessionLocked = false }
    }

    /// Screens and session lock move independently — a screen wakes to a locked login window all
    /// the time — so both facts are tracked and the run gate reads their conjunction.
    private func setDisplayVisibility(
        runEpoch: UInt64,
        _ mutate: (inout DisplayVisibility) -> Void
    ) {
        guard isActiveRun(runEpoch) else { return }
        let wasVisible = displayVisibility.isVisible
        mutate(&displayVisibility)
        let isVisible = displayVisibility.isVisible
        guard wasVisible != isVisible else { return }

        guard isVisible else {
            pendingWake?.cancel()
            pendingWake = nil
            retireAllSupervisors()
            // The one retirement that starts no successor, so the one that has to end the manual
            // cycle itself. Every other retirement is settled by whatever follows it: a newer start
            // by its successor, a removal and a suspension by the pump and the report, a stop by
            // `beginStop`, a lineage reset by the restart. Dark screens are followed by nothing
            // until they wake.
            abandonManualCycle()
            return
        }
        // Coming back is an attention event, and it takes the same path a system wake takes: one
        // coalesced catch-up round that publishes a refreshing state on its way to a fresh number.
        scheduleAttention(.wake, runEpoch: runEpoch)
    }

    func handleSystemClockChange(runEpoch: UInt64) {
        guard isActiveRun(runEpoch) else { return }
        reprojectRateLimitWallDates()
    }

    func handleCalendarDayChange(runEpoch: UInt64) {
        guard isActiveRun(runEpoch) else { return }
        startSupervisors(
            stableObserverIDs(),
            trigger: .contextChanged,
            runEpoch: runEpoch
        )
    }

    func handlePowerStateChange(runEpoch: UInt64) {
        guard isActiveRun(runEpoch) else { return }
        refreshSystemConditions()
        startSupervisors(
            stableObserverIDs(),
            trigger: .contextChanged,
            runEpoch: runEpoch
        )
    }

    func handleThermalStateChange(runEpoch: UInt64) {
        guard isActiveRun(runEpoch) else { return }
        refreshSystemConditions()
        startSupervisors(
            stableObserverIDs(),
            trigger: .contextChanged,
            runEpoch: runEpoch
        )
    }

    func handleNetworkPath(satisfied: Bool, runEpoch: UInt64) {
        guard isActiveRun(runEpoch) else { return }
        let previous = pathSatisfied
        pathSatisfied = satisfied
        updateActivityLease()

        // NWPathMonitor always emits its current state after start. That first callback establishes
        // the baseline only; neither an online nor offline baseline is a path transition.
        guard let previous else { return }
        guard satisfied else {
            startSupervisors(
                stableObserverIDs(),
                trigger: .contextChanged,
                runEpoch: runEpoch
            )
            return
        }
        guard previous == false else { return }
        scheduleAttention(.networkRestored, runEpoch: runEpoch)
    }

    private func scheduleAttention(_ trigger: PollTrigger, runEpoch: UInt64) {
        guard isActiveRun(runEpoch) else { return }
        pendingWake?.cancel()
        let clock = clock
        pendingWake = Task { @MainActor [weak self] in
            let deadline = clock.adding(PollingPolicy.wakeCoalesce, to: clock.now())
            do {
                try await clock.sleep(until: deadline, tolerance: .seconds(1))
            } catch {
                return
            }
            guard let self,
                  !Task.isCancelled,
                  self.isActiveRun(runEpoch)
            else { return }
            self.pendingWake = nil
            self.startSupervisors(
                self.stableObserverIDs(),
                trigger: trigger,
                runEpoch: runEpoch
            )
        }
    }

    private func stableObserverIDs() -> [AccountID] {
        knownConfigs.keys.sorted {
            $0.rawValue.uuidString < $1.rawValue.uuidString
        }
    }

    func refreshSystemConditions() {
        let current = systemConditions()
        isLowPowerModeEnabled = current.isLowPowerModeEnabled
        thermalPressure = current.thermalPressure
    }

    func updateActivityLease() {
        func isLive(_ activity: PollingActivityIdentity) -> Bool {
            activity.runEpoch == activeEpoch && isAccountPollable(activity.accountID)
        }
        let runningActivity = isRunning && activePollingActivities.contains(where: isLive)
        let shouldHold = !isSystemSleeping && pathSatisfied != false && runningActivity
        guard shouldHold else {
            activityLease.end()
            return
        }
        // One lease covers every flight in the air, so it carries the strongest claim any of
        // them has. One request the user is waiting for is enough to say the user is waiting.
        activityLease.begin(
            reason: "active usage request",
            isUserInitiated: activePollingActivities.contains {
                isLive($0) && PollingPolicy.isAttention($0.trigger)
            }
        )
    }
}
