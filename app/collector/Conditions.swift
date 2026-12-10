import Foundation
import QotaFolioCore

nonisolated struct PollingSystemConditions: Equatable, Sendable {
    let isLowPowerModeEnabled: Bool
    let thermalPressure: ThermalPressure
}

/// Whether any display can currently show the status strip.
///
/// The strip is the product, so a closed panel is not "invisible" — the number still has to be
/// right when the person glances up. Asleep screens and a locked session are different: nobody can
/// glance at anything, and every poll, presentation rebuild, and status-item image swap in that
/// state is spent on a screen that shows none of it.
nonisolated struct DisplayVisibility: Equatable, Sendable {
    var areScreensAsleep: Bool
    var isSessionLocked: Bool

    var isVisible: Bool {
        !areScreensAsleep && !isSessionLocked
    }
}

/// What the process tells macOS while the Collector has work in hand. `AppNapLease`, in `system/`, is the Mac's.
@MainActor public protocol ProcessActivityLeasing: AnyObject {
    /// Takes the lease, claiming only as much of the machine as the work in hand deserves.
    ///
    /// `isUserInitiated` is the whole of the difference between "somebody is waiting for this,
    /// do not nap" and "this is maintenance, schedule it however suits you". It is not a hint.
    func begin(reason: StaticString, isUserInitiated: Bool)
    func end()
}

@MainActor protocol NetworkPathMonitoring: AnyObject {
    var statusUpdates: AsyncStream<Bool> { get }
    func start()
    func cancel()
}

/// The Mac's events, as the world every account's pace reads. Each one decides again for every account.
@MainActor extension AccountsStore {
    /// Nothing is asked while the Mac sleeps, and nothing in the three seconds after it wakes, which its network
    /// needs to come back: a marked account asked at the first instant would only fail.
    func handleSleep() {
        pendingWake?.cancel()
        pendingWake = nil
        world.isAsleep = true
        scheduleAll()
        updateActivityLease()
    }

    func handleWake() {
        attendSoon(.wake)
    }

    func handleScreensDidSleep() {
        setDisplayVisibility { $0.areScreensAsleep = true }
    }

    func handleScreensDidWake() {
        setDisplayVisibility { $0.areScreensAsleep = false }
    }

    func handleSessionDidLock() {
        setDisplayVisibility { $0.isSessionLocked = true }
    }

    func handleSessionDidUnlock() {
        setDisplayVisibility { $0.isSessionLocked = false }
    }

    /// Screens and session lock move independently — a screen wakes to a locked login window all the time — so
    /// both facts are tracked, and the world is dark when either holds. Going dark holds every unmarked account at
    /// once. Coming back is an attention, three seconds later, as a wake is.
    private func setDisplayVisibility(_ change: (inout DisplayVisibility) -> Void) {
        let wasVisible = displayVisibility.isVisible
        change(&displayVisibility)
        guard wasVisible != displayVisibility.isVisible else { return }
        guard displayVisibility.isVisible else {
            world.isDark = true
            return scheduleAll()
        }
        attendSoon(.wake)
    }

    /// A refusal's wait is kept by the poll clock; the panel shows when it ends by the wall, so a changed wall
    /// clock says it again. A reset is a wall time, so every account decides again.
    func handleSystemClockChange() {
        let now = clock.now()
        for id in loops.keys {
            guard case .stale(.rateLimited) = loops[id]?.phase, let until = loops[id]?.pace.backoffUntil, now < until else { continue }
            loops[id]?.phase = .stale(.rateLimited(retryAt: clock.wallDate(for: until)))
            publish(id)
        }
        scheduleAll()
    }

    func handleConditionsChange() {
        refreshSystemConditions()
        scheduleAll()
    }

    /// A network that goes decides again. One that comes back is an attention three seconds later, which may pass a
    /// failure's wait once.
    func handleNetworkPath(satisfied: Bool) {
        let previous = pathSatisfied
        pathSatisfied = satisfied
        updateActivityLease()
        // NWPathMonitor always emits its current state after start. That first callback establishes
        // the baseline only; neither an online nor offline baseline is a path transition.
        guard let previous else { return }
        if !satisfied {
            scheduleAll()
        } else if !previous {
            attendSoon(.networkRestored)
        }
    }

    /// Asks every account for `trigger` three seconds from now, once the Mac is awake, its displays are as they
    /// are then, and its network has had the time to come back. A later call replaces an earlier one, so a wake
    /// and a network that comes back make one attention.
    private func attendSoon(_ trigger: PollTrigger) {
        pendingWake?.cancel()
        let (clock, deadline) = (clock, clock.now().adding(PollingPolicy.wakeCoalesce))
        pendingWake = Task { [weak self] in
            do {
                try await clock.sleep(until: deadline, tolerance: .seconds(1))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.pendingWake = nil
            self.world.isAsleep = false
            self.world.isDark = !self.displayVisibility.isVisible
            self.attendAll(trigger)
            self.updateActivityLease()
        }
    }

    func refreshSystemConditions() {
        let current = systemConditions()
        world.isLowPowerMode = current.isLowPowerModeEnabled
        world.thermalPressure = current.thermalPressure
    }

    func tearDownObservers() {
        for task in observerTasks {
            task.cancel()
        }
        observerTasks.removeAll()
        pendingWake?.cancel()
        pendingWake = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        pathSatisfied = nil
    }
}
