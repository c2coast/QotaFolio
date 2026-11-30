import Foundation
import QotaFolioCore

/// The Collector as the app runs it: the engine and the store, wired to the Mac's own network path,
/// power and thermal conditions and screens. The clock, the vault, the transport, the app's version,
/// the App Nap lease and the record come from the runtime.
@MainActor
public final class ProductionUsagePollingSystem {
    public let store: AccountsStore

    public init(
        clock: any PollClock,
        vault: any TokenVault,
        transport: any CancellableHTTPTransport,
        appVersion: String,
        activityLease: any ProcessActivityLeasing,
        history: UsageRecord?
    ) {
        let engine = UsagePollingEngine(clock: clock, vault: vault, transport: transport, appVersion: appVersion)
        self.store = AccountsStore(
            clock: clock,
            engine: engine,
            activityLease: activityLease,
            pathMonitorFactory: { SystemNetworkPathMonitor() },
            systemConditions: { PollingSystemConditions.current() },
            displayVisibilityProbe: { DisplayVisibility.current() },
            // This is the app's only production store, so this is the one line that decides
            // whether QotaFolio remembers anything between launches. Nil when the store did not
            // open: the accounts are then unreadable, and nothing polls.
            history: history
        )
    }

    /// Stops polling and returns when the stop has been carried out. It always returns: the
    /// stop cancels, it does not wait for a cancelled request to admit that it was cancelled.
    public func stopAndDrain() async {
        await store.beginStop().wait()
    }

    /// Waits for the askings still being written and closes the store. Call after
    /// `stopAndDrain()`, so nothing is still arriving, and inside the quit's own budget — a slow
    /// disk must delay a quit no more than anything else does. Remove My Data calls it before it
    /// removes the store's folder.
    public func closeHistory() async {
        await store.closeHistory()
    }
}
