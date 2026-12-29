import Foundation
import Observation
import OSLog
import QotaFolioModel

/// The Collector: each account's numbers, kept fresh by one loop for each account.
///
/// An account's loop is a decision and a wait. The pace, `AccountPace.next`, says when the account is next due: an
/// asking due now begins at once, and a later one sets the account's one timer. Every event that can change the
/// answer decides again: the panel, a Refresh, a session's report of work, the displays, the Mac's sleep, its
/// network, power and heat, and the end of each asking. An event never cancels an asking in the air; the asking's
/// end decides next. Only a stop, a removal, a sign-out or a new sign-in cancels one, and a cancelled asking
/// records nothing.
///
/// Everything here runs on the main actor, so an account changes in one place at a time. The network and the
/// vault are awaited.
@MainActor @Observable public final class AccountsStore: AccountsStoring {
    public private(set) var isPanelVisible = false
    public internal(set) var manualRefresh: ManualRefreshActivity?

    /// Each account's readings, as the record last read them from the store. Replaced whole when
    /// they change, after each recorded asking that added a reading and at each account's forgetting.
    public private(set) var readings: AccountReadings = [:]

    /// Each account's newest asking, as the record last published it.
    public private(set) var askings: AccountAskings = [:]

    public var hasAccount: Bool { !loops.isEmpty }

    @ObservationIgnored var loops: [AccountID: AccountLoop] = [:]
    @ObservationIgnored var world = World()
    @ObservationIgnored private(set) var isRunning = false
    @ObservationIgnored let clock: any PollClock
    @ObservationIgnored let asker: Asker
    @ObservationIgnored let activityLease: any ProcessActivityLeasing
    @ObservationIgnored let pathMonitorFactory: @MainActor () -> any NetworkPathMonitoring
    @ObservationIgnored let systemConditions: @MainActor () -> PollingSystemConditions
    @ObservationIgnored let displayVisibilityProbe: @MainActor () -> DisplayVisibility

    @ObservationIgnored var displayVisibility = DisplayVisibility(areScreensAsleep: false, isSessionLocked: false)
    @ObservationIgnored var pathSatisfied: Bool?
    @ObservationIgnored var pathMonitor: (any NetworkPathMonitoring)?
    @ObservationIgnored var observerTasks: [Task<Void, Never>] = []
    /// The attention that a wake or a network that came back makes, three seconds later.
    @ObservationIgnored var pendingWake: Task<Void, Never>?

    @ObservationIgnored var manualCycle: UInt64 = 0
    @ObservationIgnored var manualPending: Set<AccountID> = []
    @ObservationIgnored var manualLinger: Task<Void, Never>?

    /// What the app remembers between launches: the store, through the record. Absent when no
    /// store opened, and then nothing is kept.
    ///
    /// Every call on it but `close()` is synchronous and returns instantly — the store never waits
    /// on a write and never learns whether one succeeded. That is the point: a number the person is
    /// looking at must not be behind a disk.
    @ObservationIgnored let history: UsageRecord?

    /// The machine's edges come in as parameters: the clock, the vault and the network, the App Nap lease, the
    /// network path, the power and thermal conditions, and whether a screen is lit. `onTheMac`, in `system/`,
    /// hands in the Mac's own. The Collector logs under `subsystem`.
    init(
        clock: any PollClock,
        vault: QotaFolioTokenVault,
        transport: any CancellableHTTPTransport,
        appVersion: String,
        subsystem: String,
        activityLease: any ProcessActivityLeasing,
        pathMonitorFactory: @escaping @MainActor () -> any NetworkPathMonitoring,
        systemConditions: @escaping @MainActor () -> PollingSystemConditions,
        displayVisibilityProbe: @escaping @MainActor () -> DisplayVisibility,
        // No default, deliberately. An optional dependency with a quiet default is a feature
        // that can be absent and never announce it. Every caller says which it wants.
        history: UsageRecord?
    ) {
        self.clock = clock
        self.asker = Asker(clock: clock, vault: vault, transport: transport, appVersion: appVersion,
                           log: Logger(subsystem: subsystem, category: "collector"))
        self.activityLease = activityLease
        self.pathMonitorFactory = pathMonitorFactory
        self.systemConditions = systemConditions
        self.displayVisibilityProbe = displayVisibilityProbe
        self.history = history
        history?.onPublish = { [weak self] readings, askings in
            guard let self else { return }
            if self.readings != readings { self.readings = readings }
            if self.askings != askings { self.askings = askings }
        }
    }

    // MARK: - The run

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        // Ask, rather than assume the screens are awake. A background updater can relaunch this
        // agent at three in the morning, and no screen-sleep notification will ever arrive for a
        // screen that was already asleep when the process started.
        displayVisibility = displayVisibilityProbe()
        world.isDark = !displayVisibility.isVisible
        world.isAsleep = false
        refreshSystemConditions()

        // The panel is about to be openable, and the first fetch is seconds away at best. Show
        // what we last saw rather than an empty card, and time each first asking by the limits it
        // holds.
        //
        // Only on a cold start. A stop/start cycle holds newer numbers in memory than the store
        // does, and re-reading would walk the display backwards.
        if readings.isEmpty {
            history?.restoreReadings()
            for (id, own) in readings { loops[id]?.pace.resets = own.last?.limits.compactMap(\.resets) ?? [] }
        }
        history?.startWatching()
        installObservers()
        attendAll(.accountAdded)
        updateActivityLease()
    }

    /// Ends the run at once: every timer and every asking is cancelled, and nothing is asked or recorded after it.
    ///
    /// It does not wait for a cancelled request to finish dying. A usage GET is an idempotent read; one that
    /// completes after the stop returns a number nobody reads, and waiting for it would put a stalled connection
    /// between the person and a quit.
    public func stop() {
        isRunning = false
        for id in loops.keys { loops[id]?.cancel() }
        tearDownObservers()
        abandonManualCycle()
        updateActivityLease()
    }

    // MARK: - The accounts

    public func reconcile(accounts: [AccountConfig], reauthenticated: [AccountID: CredentialRevision]) {
        let incoming = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        precondition(incoming.count == accounts.count, "duplicate account IDs in polling reconcile")

        for id in sorted(loops.keys) where incoming[id] == nil {
            loops[id]?.cancel()
            loops[id] = nil
            history?.forget(id)
            manualPending.remove(id)
        }
        var attended: [AccountID] = []
        for account in accounts {
            guard let before = loops[account.id]?.config else {
                loops[account.id] = AccountLoop(account)
                attended.append(account.id)
                continue
            }
            precondition(before.provider == account.provider, "provider changes require remove and add with a fresh account ID")
            loops[account.id]?.config = account

            if reauthenticated[account.id] != nil {
                // The history stays, and the card says it until the new sign-in's first reading. Whether it is
                // this sign-in's account is the reconnect rule's to say, and `Reconnect.settle` has said it
                // before the reconnect reaches here.
                loops[account.id]?.cancel()
                loops[account.id]?.reconnected()
                history?.signedInAgain(account.id)
                attended.append(account.id)
            } else if case .connected = before.authorizationState, case .needsReauthentication = account.authorizationState {
                loops[account.id]?.cancel()
                // Only a new sign-in, or the next launch, has it asked again: a catalog that merely says connected does not.
                loops[account.id]?.last = .noReading(.needsSignIn)
                manualPending.remove(account.id)
            }
        }
        // Once every account is as the catalog has it, because an attention can end a Refresh too, and what the Refresh
        // says it read is taken from them all.
        if isRunning { for id in attended { attend(id, .accountAdded) } }
        completeManualCycleIfReady()
        updateActivityLease()
    }

    public func forgetHistory(_ id: AccountID, after: @escaping @MainActor @Sendable () async -> Void,
                              then: @escaping @MainActor () -> Void) {
        history?.forget(id, after: after, then: then)
    }

    /// Waits for the askings still being written, stops the watch, and closes the store. For a
    /// quit and for Uninstall, after `stop()`, so nothing is still arriving.
    public func closeHistory() async {
        await history?.close()
    }

    // MARK: - What turns to the numbers

    public func setPanelVisible(_ visible: Bool) {
        guard visible != isPanelVisible else { return }
        isPanelVisible = visible
        world.isPanelVisible = visible
        if visible {
            world.panelOpenedAt = clock.now()
        }
        guard isRunning else { return }
        if visible { attendAll(.panelOpened) } else { scheduleAll() }
    }

    public func reportWork(on accounts: Set<AccountID>) {
        guard isRunning else { return }
        let now = clock.now()
        for id in sorted(accounts) where loops[id]?.isAsked == true {
            if loops[id]?.pace.mark(at: now) == true { schedule(id) }
        }
        updateActivityLease()
    }

    public func requestRefresh(_ id: AccountID) {
        guard isRunning else { return }
        attend(id, .manual)
    }

    /// The footer's Refresh: every account the store asks is asked now, where its gates allow, and the
    /// refresh is over when each one's asking has ended or was refused.
    public func requestRefreshAll() {
        guard isRunning else { return }
        if case .inProgress = manualRefresh { return }
        manualLinger?.cancel()
        manualLinger = nil

        precondition(manualCycle != .max, "manual refresh cycle ID exhausted")
        manualCycle += 1
        manualPending = Set(loops.keys.filter { loops[$0]?.isAsked == true })
        manualRefresh = .inProgress(id: manualCycle)
        completeManualCycleIfReady()
        for id in sorted(manualPending) { attend(id, .manual) }
    }

    /// Ends this account's part of a Refresh, if it has one: its asking ended or was refused, or it is no
    /// longer asked.
    func settleManualParticipant(_ id: AccountID) {
        guard manualPending.remove(id) != nil else { return }
        completeManualCycleIfReady()
    }

    /// Ends the Refresh once no account's part is left. What it read is taken from the loops: the last asking to end
    /// is still being written, so `askings` says how that account's asking before it ended.
    func completeManualCycleIfReady() {
        guard manualPending.isEmpty, case .inProgress(let cycle) = manualRefresh else { return }
        manualRefresh = .completed(id: cycle, read: Set(loops.filter { $0.value.isRead }.keys))
        let (clock, deadline) = (clock, clock.now().adding(PollingPolicy.manualCompletionLinger))
        manualLinger = Task { [weak self] in
            do {
                try await clock.sleep(until: deadline, tolerance: .seconds(1))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, case .completed(cycle, _) = self.manualRefresh else { return }
            self.manualRefresh = nil
            self.manualLinger = nil
        }
    }

    /// Ends an unfinished Refresh without claiming it finished, when the run stops: a refresh that did not
    /// happen must not show a tick. Clearing it puts the button back.
    func abandonManualCycle() {
        manualLinger?.cancel()
        manualLinger = nil
        manualPending.removeAll()
        manualRefresh = nil
    }

    func sorted<S: Sequence<AccountID>>(_ ids: S) -> [AccountID] {
        ids.sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
    }
}
