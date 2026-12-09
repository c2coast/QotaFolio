import Foundation
import Observation
import QotaFolioCore

/// What a caller of `stop()` waits on: the moment the pump has actually carried the stop out —
/// every supervisor cancelled, every flight cancelled, no new request possible.
///
/// It always arrives, and it deliberately does not wait for the cancelled work to finish dying.
/// A usage GET is an idempotent read; one that completes after the stop returns a number nobody
/// reads. Waiting for it would put a stalled TLS handshake between the user and a quit.
@MainActor final class StopDrain {
    private(set) var isComplete = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isComplete else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func complete() {
        guard !isComplete else { return }
        isComplete = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.resume()
        }
    }
}

/// The accounts the app polls, and what the panel, the menu bar and the alerts read of them through
/// `AccountsStoring`. It tells the engine of each account, starts each account's next poll on the pace
/// `AdaptiveCadence` sets, and records every settled poll through `UsageRecord`. When it starts, it
/// installs the observers of the Mac's sleep, screens, session lock, power, heat and clock from `system/`.
@MainActor @Observable public final class AccountsStore: AccountsStoring, PollReporting {
    public internal(set) var snapshots: [AccountID: UsageSnapshot] = [:]
    public internal(set) var pollStatus: [AccountID: AccountPollStatus] = [:]
    public internal(set) var isPanelVisible = false
    public internal(set) var manualRefresh: ManualRefreshActivity?

    /// Each account's readings, as the record last read them from the store. Replaced whole when
    /// they change, after each recorded asking that added a reading and each account forgotten.
    public private(set) var readings: AccountReadings = [:]

    /// Each account's newest asking, as the record last published it.
    public private(set) var askings: AccountAskings = [:]

    /// Whether quota updates are still running for this run of the app.
    ///
    /// Nothing can stop them. The engine cancels, clears and carries on; there is no state in
    /// which the app is alive and its numbers are permanently frozen, so this answers `.running`
    /// for the life of the process.
    public var usageUpdates: UsageUpdatesState { .running }

    @ObservationIgnored let engine: any UsagePollingEngineDriving
    @ObservationIgnored let activityLease: any ProcessActivityLeasing
    @ObservationIgnored let systemConditions: @MainActor () -> PollingSystemConditions

    /// One monotonic sequence behind every "is this still the message I asked for?" stamp in the
    /// store: the run, each account mutation, each attention trigger, each supervisor. They are
    /// different questions with different lifetimes, so they keep their own latches — but they
    /// draw from one well, so there is one place to bump and none to forget.
    @ObservationIgnored private var epochCounter: UInt64 = 0
    @ObservationIgnored private(set) var activeEpoch: UInt64?
    @ObservationIgnored var accountEpoch: [AccountID: UInt64] = [:]

    @ObservationIgnored var supervisors: [AccountID: SupervisorHandle] = [:]
    /// Which epoch of each account the engine has finished being told about.
    ///
    /// Equal to `accountEpoch[id]` means the engine holds the account as the store now
    /// understands it: established, not mid-suspension, not mid-reconnect. That one comparison
    /// is what starts a supervisor, and it is the whole of "is this still the account I asked
    /// about?".
    @ObservationIgnored var engineEpoch: [AccountID: UInt64] = [:]
    @ObservationIgnored var lastReport: [AccountID: PollReport] = [:]
    @ObservationIgnored var pendingNextAttemptDeadline: [AccountID: PollInstant] = [:]
    @ObservationIgnored var lastPanelOpenAt: PollInstant?
    @ObservationIgnored var pendingAttention: [AccountID: PendingAttention] = [:]
    @ObservationIgnored let ops: AsyncStream<StoreEngineOperation>.Continuation
    @ObservationIgnored private var pump: Task<Void, Never>?
    @ObservationIgnored var isRunning = false
    @ObservationIgnored private var stopDrain: StopDrain?

    @ObservationIgnored var isSystemSleeping = false
    @ObservationIgnored var activePollingActivities: Set<PollingActivityIdentity> = []
    @ObservationIgnored var manualCycleCounter: UInt64 = 0
    @ObservationIgnored var manualPending: Set<AccountID> = []
    /// Accounts whose manual refresh arrived before the engine had been told about them. One set,
    /// filled when a refresh cannot start and drained the moment the engine catches up.
    @ObservationIgnored var deferredManualAccounts: Set<AccountID> = []
    @ObservationIgnored var manualLinger: Task<Void, Never>?

    @ObservationIgnored let clock: any PollClock
    @ObservationIgnored var knownConfigs: [AccountID: AccountConfig] = [:]
    @ObservationIgnored var observerTasks: [Task<Void, Never>] = []
    @ObservationIgnored var pathMonitor: (any NetworkPathMonitoring)?
    @ObservationIgnored var pendingWake: Task<Void, Never>?
    @ObservationIgnored var isLowPowerModeEnabled: Bool
    @ObservationIgnored var thermalPressure: ThermalPressure
    @ObservationIgnored var pathSatisfied: Bool?
    @ObservationIgnored var displayVisibility = DisplayVisibility(
        areScreensAsleep: false,
        isSessionLocked: false
    )
    @ObservationIgnored let pathMonitorFactory: @MainActor () -> any NetworkPathMonitoring
    @ObservationIgnored let displayVisibilityProbe: @MainActor () -> DisplayVisibility

    /// What the app remembers between launches: the store, through the record. Absent when no
    /// store opened, and then nothing is kept.
    ///
    /// Every call on it but `close()` is synchronous and returns instantly — the store never waits
    /// on a write and never learns whether one succeeded. That is the point: a number the user is looking at
    /// must not be behind a disk.
    @ObservationIgnored let history: UsageRecord?

    /// The machine's edges come in as parameters: the clock, the network path, the power and thermal
    /// conditions, and whether a screen is lit. `ProductionUsagePollingSystem`, in `system/`, hands in
    /// the Mac's own.
    internal init(
        clock: any PollClock,
        engine: any UsagePollingEngineDriving,
        activityLease: any ProcessActivityLeasing,
        pathMonitorFactory: @escaping @MainActor () -> any NetworkPathMonitoring,
        systemConditions: @escaping @MainActor () -> PollingSystemConditions,
        displayVisibilityProbe: @escaping @MainActor () -> DisplayVisibility,
        // No default, deliberately. An optional dependency with a quiet default is a feature
        // that can be absent and never announce it. Every caller says which it wants.
        history: UsageRecord?
    ) {
        self.clock = clock
        self.engine = engine
        self.activityLease = activityLease
        self.history = history
        let initialConditions = systemConditions()
        self.isLowPowerModeEnabled = initialConditions.isLowPowerModeEnabled
        self.thermalPressure = initialConditions.thermalPressure
        self.pathMonitorFactory = pathMonitorFactory
        self.systemConditions = systemConditions
        self.displayVisibilityProbe = displayVisibilityProbe

        let (stream, continuation) = AsyncStream<StoreEngineOperation>.makeStream(
            bufferingPolicy: .unbounded
        )
        self.ops = continuation

        history?.onPublish = { [weak self] readings, askings in
            guard let self else { return }
            if self.readings != readings { self.readings = readings }
            if self.askings != askings { self.askings = askings }
        }

        self.pump = Task { @MainActor [weak self] in
            for await operation in stream {
                guard let self else { return }
                await self.apply(operation)
            }
        }
        continuation.yield(.attach)
    }

    deinit {
        ops.finish()
    }

    // MARK: - Run lifecycle

    public func start() {
        guard !isRunning else { return }
        stopDrain = nil
        let epoch = mintEpoch()
        activeEpoch = epoch
        isRunning = true
        isSystemSleeping = false
        // Ask, rather than assume the screens are awake. A background updater can relaunch this
        // agent at three in the morning, and no screen-sleep notification will ever arrive for a
        // screen that was already asleep when the process started.
        displayVisibility = displayVisibilityProbe()
        refreshSystemConditions()

        // The panel is about to be openable, and the first fetch is seconds away at best. Show
        // what we last saw rather than an empty card — each snapshot carries its own age, so a
        // stale number is offered as a stale number and never as news.
        //
        // Only on a cold start. A stop/start cycle holds newer numbers in memory than the store
        // does, and re-reading would walk the display backwards.
        if snapshots.isEmpty, let restored = history?.restoreSnapshots(providers: knownConfigs.mapValues(\.provider)), !restored.isEmpty {
            snapshots = restored
        }
        if readings.isEmpty {
            history?.restoreReadings()
        }
        history?.startWatching()

        let configs = stableConfigs()
        ops.yield(
            .upsert(
                configs,
                accountEpochs: operationEpochs(for: configs),
                startWith: .accountAdded,
                epoch: epoch
            )
        )
        installObservers(runEpoch: epoch)
        updateActivityLease()
    }

    public func stop() {
        _ = beginStop()
    }

    /// Ends the run and hands back the thing to wait on. Idempotent within a run: a second call
    /// returns the same drain rather than issuing a second stop.
    @discardableResult
    func beginStop() -> StopDrain {
        if let stopDrain {
            return stopDrain
        }

        let drain = StopDrain()
        stopDrain = drain
        isRunning = false
        activeEpoch = nil

        retireAllSupervisors()
        pendingAttention.removeAll()
        pendingNextAttemptDeadline.removeAll()
        tearDownObservers()

        abandonManualCycle()

        ops.yield(.stopAll(drain: drain))
        updateActivityLease()
        return drain
    }

    // MARK: - Identity and epochs

    /// Whether the engine holds this account as the store now understands it.
    ///
    /// A supervisor is never born before this is true: not before the account exists inside
    /// the engine, not while a suspension is in the pump, and not while a Reconnect is. Three
    /// prerequisites, one comparison.
    func isEstablishedInEngine(_ id: AccountID) -> Bool {
        guard let epoch = accountEpoch[id] else { return false }
        return engineEpoch[id] == epoch
    }

    func markEstablished(_ id: AccountID, at epoch: UInt64?) {
        guard let epoch, accountEpoch[id] == epoch else { return }
        engineEpoch[id] = epoch
    }

    func isAccountPollable(_ id: AccountID) -> Bool {
        guard let config = knownConfigs[id] else { return false }
        guard case .connected = config.authorizationState else { return false }
        return PollingPolicy.isPollable(
            pollStatus[id]?.phase ?? .waitingForFirstSnapshot
        )
    }

    func mintEpoch() -> UInt64 {
        precondition(epochCounter != .max, "polling epoch exhausted")
        epochCounter += 1
        return epochCounter
    }

    func mintAccountEpoch(for id: AccountID) -> UInt64 {
        let epoch = mintEpoch()
        accountEpoch[id] = epoch
        return epoch
    }

    private func operationEpochs(for configs: [AccountConfig]) -> [AccountID: UInt64] {
        Dictionary(uniqueKeysWithValues: configs.compactMap { config in
            accountEpoch[config.id].map { (config.id, $0) }
        })
    }

    private func stableConfigs() -> [AccountConfig] {
        stableIDs(knownConfigs.keys).compactMap { knownConfigs[$0] }
    }

    func stableIDs<S: Sequence>(_ ids: S) -> [AccountID]
    where S.Element == AccountID {
        ids.sorted { lhs, rhs in
            lhs.rawValue.uuidString < rhs.rawValue.uuidString
        }
    }
}
