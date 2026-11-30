import AppKit
import CoreGraphics
import Foundation
import QotaFolioCore

/// The names macOS posts when the session locks and unlocks. They carry no symbol and no
/// entitlement — they are ordinary distributed notifications, and they are the only signal the
/// system offers for a locked session that still has its screens lit.
nonisolated enum SessionLockNotification {
    static let locked = Notification.Name("com.apple.screenIsLocked")
    static let unlocked = Notification.Name("com.apple.screenIsUnlocked")
}

nonisolated extension DisplayVisibility {
    /// Seeds the run. Transitions come from the notifications; this answers the one question the
    /// notifications cannot — what was already true when the process started.
    @MainActor static func current() -> DisplayVisibility {
        DisplayVisibility(
            areScreensAsleep: CGDisplayIsAsleep(CGMainDisplayID()) != 0,
            isSessionLocked: isSessionLocked()
        )
    }

    @MainActor private static func isSessionLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else {
            return false
        }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}

@MainActor extension AccountsStore {
    func installObservers(runEpoch: UInt64) {
        guard isActiveRun(runEpoch) else { return }
        guard observerTasks.isEmpty, pathMonitor == nil else {
            assertionFailure("polling observers installed twice")
            return
        }

        observerTasks.append(Task { @MainActor [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(
                named: NSWorkspace.willSleepNotification
            ) {
                guard !Task.isCancelled,
                      let self,
                      self.isActiveRun(runEpoch)
                else { return }
                self.handleSleep(runEpoch: runEpoch)
            }
        })

        observerTasks.append(Task { @MainActor [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(
                named: NSWorkspace.didWakeNotification
            ) {
                guard !Task.isCancelled,
                      let self,
                      self.isActiveRun(runEpoch)
                else { return }
                self.handleWake(runEpoch: runEpoch)
            }
        })

        observerTasks.append(Task { @MainActor [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(
                named: NSWorkspace.screensDidSleepNotification
            ) {
                guard !Task.isCancelled,
                      let self,
                      self.isActiveRun(runEpoch)
                else { return }
                self.handleScreensDidSleep(runEpoch: runEpoch)
            }
        })

        observerTasks.append(Task { @MainActor [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(
                named: NSWorkspace.screensDidWakeNotification
            ) {
                guard !Task.isCancelled,
                      let self,
                      self.isActiveRun(runEpoch)
                else { return }
                self.handleScreensDidWake(runEpoch: runEpoch)
            }
        })

        observerTasks.append(Task { @MainActor [weak self] in
            for await _ in DistributedNotificationCenter.default().notifications(
                named: SessionLockNotification.locked
            ) {
                guard !Task.isCancelled,
                      let self,
                      self.isActiveRun(runEpoch)
                else { return }
                self.handleSessionDidLock(runEpoch: runEpoch)
            }
        })

        observerTasks.append(Task { @MainActor [weak self] in
            for await _ in DistributedNotificationCenter.default().notifications(
                named: SessionLockNotification.unlocked
            ) {
                guard !Task.isCancelled,
                      let self,
                      self.isActiveRun(runEpoch)
                else { return }
                self.handleSessionDidUnlock(runEpoch: runEpoch)
            }
        })

        observerTasks.append(Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: ProcessInfo.thermalStateDidChangeNotification
            ) {
                guard !Task.isCancelled,
                      let self,
                      self.isActiveRun(runEpoch)
                else { return }
                self.handleThermalStateChange(runEpoch: runEpoch)
            }
        })

        observerTasks.append(Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: .NSProcessInfoPowerStateDidChange
            ) {
                guard !Task.isCancelled,
                      let self,
                      self.isActiveRun(runEpoch)
                else { return }
                self.handlePowerStateChange(runEpoch: runEpoch)
            }
        })

        observerTasks.append(Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: .NSSystemClockDidChange
            ) {
                guard !Task.isCancelled,
                      let self,
                      self.isActiveRun(runEpoch)
                else { return }
                self.handleSystemClockChange(runEpoch: runEpoch)
            }
        })

        observerTasks.append(Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: .NSCalendarDayChanged
            ) {
                guard !Task.isCancelled,
                      let self,
                      self.isActiveRun(runEpoch)
                else { return }
                self.handleCalendarDayChange(runEpoch: runEpoch)
            }
        })

        let monitor = pathMonitorFactory()
        pathMonitor = monitor
        observerTasks.append(Task { @MainActor [weak self, weak monitor] in
            guard let monitor else { return }
            for await satisfied in monitor.statusUpdates {
                guard !Task.isCancelled,
                      let self,
                      self.isActiveRun(runEpoch),
                      self.pathMonitor === monitor
                else { return }
                self.handleNetworkPath(satisfied: satisfied, runEpoch: runEpoch)
            }
        })
        monitor.start()
    }
}

nonisolated extension PollingSystemConditions {
    @MainActor static func current() -> PollingSystemConditions {
        PollingSystemConditions(
            isLowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled,
            thermalPressure: AccountsStore.pressure(for: ProcessInfo.processInfo.thermalState)
        )
    }
}

@MainActor extension AccountsStore {
    static func pressure(
        for state: ProcessInfo.ThermalState
    ) -> ThermalPressure {
        switch state {
        case .nominal:
            .nominal
        case .fair:
            .fair
        case .serious:
            .serious
        case .critical:
            .critical
        @unknown default:
            .critical
        }
    }
}
