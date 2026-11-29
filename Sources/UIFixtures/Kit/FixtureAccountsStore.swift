import Foundation
import Observation
import QotaFolioCore
import QotaFolioKit

@MainActor @Observable public final class FixtureAccountsStore: AccountsStoring {
    public private(set) var snapshots: [AccountID: UsageSnapshot]
    public private(set) var pollStatus: [AccountID: AccountPollStatus]
    public private(set) var isPanelVisible: Bool
    public private(set) var manualRefresh: ManualRefreshActivity?
    public private(set) var usageUpdates: UsageUpdatesState
    /// Each account's readings: its polls as the store keeps them, read as the Engine reads them.
    /// Empty until `replay(_:)`.
    public private(set) var readings: AccountReadings = [:]

    @ObservationIgnored public private(set) var isRunning = false
    @ObservationIgnored public private(set) var refreshAllCallCount = 0
    @ObservationIgnored public private(set) var refreshRequests: [AccountID] = []
    @ObservationIgnored private var refreshID: UInt64 = 0

    public init(
        snapshots: [AccountID: UsageSnapshot] = [:],
        pollStatus: [AccountID: AccountPollStatus] = [:],
        isPanelVisible: Bool = false,
        manualRefresh: ManualRefreshActivity? = nil,
        usageUpdates: UsageUpdatesState = .running
    ) {
        self.snapshots = snapshots
        self.pollStatus = pollStatus
        self.isPanelVisible = isPanelVisible
        self.manualRefresh = manualRefresh
        self.usageUpdates = usageUpdates
    }

    public func start() {
        isRunning = true
    }

    public func stop() {
        isRunning = false
        manualRefresh = nil
    }

    public func reconcile(
        accounts: [AccountConfig],
        reauthenticated: [AccountID: CredentialRevision]
    ) {
        let liveIDs = Set(accounts.map(\.id))
        snapshots = snapshots.filter { liveIDs.contains($0.key) }
        pollStatus = pollStatus.filter { liveIDs.contains($0.key) }
        for id in reauthenticated.keys {
            snapshots[id] = nil
        }
    }

    public func setPanelVisible(_ visible: Bool) {
        isPanelVisible = visible
    }

    public func requestRefreshAll() {
        guard manualRefresh == nil else { return }
        refreshAllCallCount += 1
        refreshID &+= 1
        manualRefresh = .inProgress(id: refreshID, total: pollStatus.count)
    }

    public func requestRefresh(_ id: AccountID) {
        refreshRequests.append(id)
    }

    /// Takes a scenario's polls, or with none its snapshots alone, and publishes the readings the
    /// app would read from its store.
    public func replay(_ polls: [AccountID: [UsageSnapshot]]?) {
        readings = (polls ?? snapshots.mapValues { [$0] }).reduce(into: [:]) { readings, account in
            readings[account.key] = account.value.map { $0.reading(of: account.key) }
        }
    }

    /// One poll arriving, as the app records it: its reading and its snapshot published.
    public func record(_ snapshot: UsageSnapshot, for id: AccountID) {
        snapshots[id] = snapshot
        readings[id, default: []].append(snapshot.reading(of: id))
    }
}
