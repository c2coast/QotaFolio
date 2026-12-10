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
    /// Hears the Mac's sleep and wake, its screens, its session lock, its heat and power, its clock and its network
    /// path, until `tearDownObservers()`.
    func installObservers() {
        guard observerTasks.isEmpty, pathMonitor == nil else {
            assertionFailure("polling observers installed twice")
            return
        }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.willSleepNotification) { $0.handleSleep() }
        observe(workspace, NSWorkspace.didWakeNotification) { $0.handleWake() }
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.handleScreensDidSleep() }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.handleScreensDidWake() }
        observe(DistributedNotificationCenter.default(), SessionLockNotification.locked) { $0.handleSessionDidLock() }
        observe(DistributedNotificationCenter.default(), SessionLockNotification.unlocked) { $0.handleSessionDidUnlock() }
        observe(.default, ProcessInfo.thermalStateDidChangeNotification) { $0.handleConditionsChange() }
        observe(.default, .NSProcessInfoPowerStateDidChange) { $0.handleConditionsChange() }
        observe(.default, .NSSystemClockDidChange) { $0.handleSystemClockChange() }

        let monitor = pathMonitorFactory()
        pathMonitor = monitor
        observerTasks.append(Task { [weak self, weak monitor] in
            guard let monitor else { return }
            for await satisfied in monitor.statusUpdates {
                guard !Task.isCancelled, let self, self.pathMonitor === monitor else { return }
                self.handleNetworkPath(satisfied: satisfied)
            }
        })
        monitor.start()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ handle: @escaping @MainActor (AccountsStore) -> Void) {
        observerTasks.append(Task { [weak self] in
            for await _ in center.notifications(named: name) {
                guard !Task.isCancelled, let self else { return }
                handle(self)
            }
        })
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
