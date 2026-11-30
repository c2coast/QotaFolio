import Foundation
import Kit
import Observation
import QotaFolioCore
import QotaFolioKit

@MainActor @Observable public final class FixtureAccountsStore: AccountsStoring {
    public private(set) var snapshots: [QotaFolioModel.AccountID: UsageSnapshot]
    public private(set) var pollStatus: [QotaFolioModel.AccountID: AccountPollStatus]
    public private(set) var isPanelVisible: Bool
    public private(set) var manualRefresh: ManualRefreshActivity?
    public private(set) var usageUpdates: UsageUpdatesState
    /// Each account's readings: its polls as the store keeps them, read as the Engine reads them.
    /// Empty until `replay(_:)`.
    public private(set) var readings: AccountReadings = [:]
    /// Each account's newest asking. Empty until `replay(_:)`.
    public private(set) var askings: AccountAskings = [:]

    @ObservationIgnored public private(set) var isRunning = false
    @ObservationIgnored public private(set) var refreshAllCallCount = 0
    @ObservationIgnored public private(set) var refreshRequests: [QotaFolioModel.AccountID] = []
    @ObservationIgnored private var refreshID: UInt64 = 0

    public init(
        snapshots: [QotaFolioModel.AccountID: UsageSnapshot] = [:],
        pollStatus: [QotaFolioModel.AccountID: AccountPollStatus] = [:],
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
        reauthenticated: [QotaFolioModel.AccountID: CredentialRevision]
    ) {
        let liveIDs = Set(accounts.map(\.id))
        snapshots = snapshots.filter { liveIDs.contains($0.key) }
        pollStatus = pollStatus.filter { liveIDs.contains($0.key) }
        for id in reauthenticated.keys {
            snapshots[id] = nil
        }
    }

    public func forgetHistory(_ id: QotaFolioModel.AccountID, after: @escaping @MainActor @Sendable () async -> Void,
                              then: @escaping @MainActor () -> Void) {
        readings[id] = nil
        askings[id] = nil
        then()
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

    public func requestRefresh(_ id: QotaFolioModel.AccountID) {
        refreshRequests.append(id)
    }

    /// Takes a scenario's polls and poll statuses as the askings the app would have recorded,
    /// `FixtureHistoryStore.askings`, and publishes what the app would read from its store: each
    /// account's readings and its newest asking.
    public func replay(polls: [QotaFolioModel.AccountID: [UsageSnapshot]], statuses: [QotaFolioModel.AccountID: AccountPollStatus]) {
        let askings = FixtureHistoryStore.askings(polls: polls, statuses: statuses)
        readings = askings.mapValues { askings in
            askings.compactMap { asking in
                guard case .reading(let sent) = asking.outcome else { return nil }
                return sent.reading
            }
        }
        self.askings = askings.compactMapValues(\.last)
    }

    /// One poll arriving, as the app records it: its reading, its asking and its snapshot published.
    public func record(_ snapshot: UsageSnapshot, for id: QotaFolioModel.AccountID) {
        snapshots[id] = snapshot
        guard let asking = Asking(account: id, at: snapshot.fetchedAt, trigger: .scheduled, took: .zero, reading: SentReading(snapshot, of: id), phase: .current),
              case .reading(let sent) = asking.outcome else { return }
        readings[id, default: []].append(sent.reading)
        askings[id] = asking
    }
}
