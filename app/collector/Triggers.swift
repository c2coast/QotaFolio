import Foundation
import QotaFolioCore

@MainActor extension AccountsStore {
    // MARK: - Triggers

    public func setPanelVisible(_ visible: Bool) {
        guard visible != isPanelVisible else { return }
        isPanelVisible = visible
        if visible {
            lastPanelOpenAt = clock.now()
        }
        guard let epoch = activeEpoch else { return }
        startSupervisors(
            stableIDs(knownConfigs.keys),
            trigger: visible ? .panelOpened : .contextChanged,
            runEpoch: epoch
        )
    }

    public func requestRefreshAll() {
        guard isRunning, let epoch = activeEpoch else { return }
        if case .inProgress = manualRefresh { return }

        manualLinger?.cancel()
        manualLinger = nil
        manualRefresh = nil

        precondition(manualCycleCounter != .max, "manual refresh cycle ID exhausted")
        manualCycleCounter += 1
        let cycle = manualCycleCounter
        let participants = Set(knownConfigs.keys.filter(isAccountPollable))

        manualPending = participants
        manualRefresh = .inProgress(id: cycle, total: participants.count)

        guard !participants.isEmpty else {
            completeManualCycle(cycle)
            return
        }

        let ready = participants.filter(isEstablishedInEngine)
        deferredManualAccounts.formUnion(participants.subtracting(ready))
        startSupervisors(stableIDs(ready), trigger: .manual, runEpoch: epoch)
    }

    public func requestRefresh(_ id: AccountID) {
        guard isRunning, let epoch = activeEpoch, isAccountPollable(id) else { return }
        guard isEstablishedInEngine(id) else {
            deferredManualAccounts.insert(id)
            return
        }
        startSupervisors([id], trigger: .manual, runEpoch: epoch)
    }

    func reprojectRateLimitWallDates() {
        guard let epoch = activeEpoch, isActiveRun(epoch) else { return }
        ops.yield(.reprojectRateLimitWallDates(epoch: epoch))
    }


    // MARK: - Manual refresh

    func activeCycleID(covering id: AccountID) -> UInt64? {
        manualPending.contains(id) ? manualCycleCounter : nil
    }

    func completeManualCycleIfReady() {
        guard manualPending.isEmpty else { return }
        guard case .inProgress(let cycle, _) = manualRefresh else { return }
        completeManualCycle(cycle, runEpoch: activeEpoch)
    }

    private func completeManualCycle(_ cycle: UInt64, runEpoch: UInt64? = nil) {
        guard cycle == manualCycleCounter else { return }
        if let runEpoch, !isActiveRun(runEpoch) { return }
        manualPending.removeAll()
        manualRefresh = .completed(id: cycle, at: clock.wallNow())
        armManualCompletionLinger(cycle, completionRunEpoch: activeEpoch)
    }

    private func armManualCompletionLinger(
        _ cycle: UInt64,
        completionRunEpoch: UInt64?
    ) {
        manualLinger?.cancel()
        let clock = clock
        manualLinger = Task { @MainActor [weak self] in
            let deadline = clock.adding(
                PollingPolicy.manualCompletionLinger,
                to: clock.now()
            )
            do {
                try await clock.sleep(until: deadline, tolerance: .seconds(1))
            } catch {
                return
            }
            guard let self,
                  !Task.isCancelled,
                  self.activeEpoch == completionRunEpoch
            else { return }
            if case .completed(let publishedCycle, _) = self.manualRefresh,
               publishedCycle == cycle
            {
                self.manualRefresh = nil
                self.manualLinger = nil
            }
        }
    }

    func settleManualParticipant(_ id: AccountID) {
        guard manualPending.remove(id) != nil else { return }
        deferredManualAccounts.remove(id)
        completeManualCycleIfReady()
    }

    /// Ends an unfinished manual refresh without claiming it finished.
    ///
    /// Two callers, one meaning: every supervisor carrying this cycle has been dropped and none
    /// of them will be replaced, so nothing is left that could ever settle it. `beginStop()` is
    /// one — the run is over. `setDisplayVisibility` is the other: retiring the supervisors when
    /// the screens go dark starts no successors, and `startSupervisors` refuses to start any while the
    /// screens are dark, so without this call `manualPending` keeps the accounts, `manualRefresh`
    /// stays `.inProgress`, `requestRefreshAll()` returns at its first guard, and the spinner
    /// turns for as long as the screens sleep.
    ///
    /// Not `.completed`: a refresh that did not happen must not show a tick. Clearing it is the
    /// honest end, and it puts the button back. Nothing is lost by ending it — an unfinished
    /// manual refresh on a dark screen has no reader — and coming back is already an attention
    /// event that fetches a fresh number.
    ///
    /// The cycle counter is deliberately not bumped. A late acknowledgement from a supervisor
    /// that was already inside the engine still matches the counter, finds nothing in
    /// `manualPending`, and stops there.
    func abandonManualCycle() {
        manualLinger?.cancel()
        manualLinger = nil
        manualPending.removeAll()
        deferredManualAccounts.removeAll()
        manualRefresh = nil
    }
}
