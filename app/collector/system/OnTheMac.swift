import Foundation
import QotaFolioCore

@MainActor public extension AccountsStore {
    /// The Collector as the app runs it: the store on the Mac's own network path, power and thermal conditions,
    /// screens and App Nap. The clock, the vault, the transport, the app's version, the subsystem it logs under and
    /// the record come from the runtime.
    static func onTheMac(clock: any PollClock, vault: QotaFolioTokenVault, transport: any CancellableHTTPTransport, appVersion: String,
                         subsystem: String, history: UsageRecord?) -> AccountsStore {
        AccountsStore(
            clock: clock, vault: vault, transport: transport, appVersion: appVersion, subsystem: subsystem,
            activityLease: AppNapLease(),
            pathMonitorFactory: { SystemNetworkPathMonitor() },
            systemConditions: { PollingSystemConditions.current() },
            displayVisibilityProbe: { DisplayVisibility.current() },
            // This is the app's only production store, so this is the one line that decides
            // whether QotaFolio remembers anything between launches. Nil when the store did not
            // open: the accounts are then unreadable, and nothing polls.
            history: history
        )
    }
}
