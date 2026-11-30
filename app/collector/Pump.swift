import Foundation
import QotaFolioCore

nonisolated enum StoreEngineOperation: Sendable {
    case attach
    case reprojectRateLimitWallDates(epoch: UInt64)
    case upsert(
        [AccountConfig],
        accountEpochs: [AccountID: UInt64],
        startWith: PollTrigger?,
        epoch: UInt64?
    )
    case suspend(AccountID, accountEpoch: UInt64)
    case resetLineage(AccountID, CredentialRevision, accountEpoch: UInt64, epoch: UInt64?)
    case remove(AccountID, accountEpoch: UInt64)
    case stopAll(drain: StopDrain)
}

@MainActor extension AccountsStore {
    // MARK: - Engine reports

    /// One question, asked once: is this still the account I asked about?
    ///
    /// A flight from a grant the user has replaced, a suspension answered after a Remove, a
    /// report about a row that no longer exists — every one of them fails this comparison,
    /// because every operation that changes what an account *is* mints a new epoch before the
    /// engine is told.
    func receive(_ report: PollReport) {
        let id = report.accountID
        guard knownConfigs[id] != nil, accountEpoch[id] == report.epoch else { return }
        applyAcceptedReport(report)
    }

    func manualParticipantSettled(_ id: AccountID, cycle: UInt64) {
        guard cycle == manualCycleCounter else { return }
        guard manualPending.remove(id) != nil else { return }
        deferredManualAccounts.remove(id)
        completeManualCycleIfReady()
    }

    func pollingActivityDidBegin(_ activity: PollingActivityIdentity) {
        guard isActiveRun(activity.runEpoch) else { return }
        activePollingActivities.insert(activity)
        updateActivityLease()
    }

    func pollingActivityDidEnd(_ activity: PollingActivityIdentity) {
        activePollingActivities.remove(activity)
        updateActivityLease()
    }

    private func applyAcceptedReport(_ report: PollReport) {
        let id = report.accountID
        lastReport[id] = report
        history?.record(report)

        switch report.reading {
        case .unchanged:
            break
        case .replaced(let reading):
            // The old tree's card reads the snapshot. `receive` admitted the report only for an
            // account the store knows, so its provider is known.
            if let provider = knownConfigs[id]?.provider {
                adoptSnapshot(UsageSnapshot(reading, provider: provider), for: id)
            }
        case .cleared:
            snapshots[id] = nil
            // History leaves with the lineage. A cleared snapshot means this row now points at a
            // different grant, and the app itself has stopped trusting its old numbers. Carrying
            // a trace across that would let two accounts' usage be spliced into one line, and
            // the Engine would read the join as a pace — wrong in a way nobody could see.
            //
            // The cost is the account's whole history in the store after a reconnect: its readings,
            // its askings and its answers. The alternative is a confident wrong forecast, which is
            // the one thing this app must not produce.
            history?.forget(id)
        }

        let pollable = PollingPolicy.isPollable(report.phase)
        if !pollable {
            pendingNextAttemptDeadline[id] = nil
        }
        publishStatus(for: id)
        updateActivityLease()
        if !pollable {
            settleManualParticipant(id)
        }
    }

    /// Waits for the askings still being written, stops the watch, and closes the store. For a
    /// quit and for Remove My Data, after polling has stopped, so nothing is still arriving.
    public func closeHistory() async {
        await history?.close()
    }

    /// The one place a fresh usage reading enters the store.
    ///
    /// Every successful poll arrives here, including one that repeats the last numbers exactly;
    /// its asking is already on its way to the store, because an unchanged reading is still a
    /// measurement. Only the *published* value is deduplicated, and only to spare the panel a
    /// redraw it does not need.
    private func adoptSnapshot(_ snapshot: UsageSnapshot, for id: AccountID) {
        guard snapshots[id] != snapshot else { return }
        snapshots[id] = snapshot
    }

    // MARK: - The pump

    func apply(_ operation: StoreEngineOperation) async {
        switch operation {
        case .attach:
            await engine.attach(self)

        case .reprojectRateLimitWallDates(let epoch):
            guard isActiveRun(epoch) else { return }
            await engine.reprojectRateLimitWallDates()

        case .upsert(let configs, let epochs, let trigger, let epoch):
            // Upsert is a prerequisite, not a terminal mutation. A later reset or suspend may
            // supersede its supervisor start, but it must not erase the only operation that
            // establishes engine state.
            let current = configs.filter { knownConfigs[$0.id] != nil }
            guard !current.isEmpty else { return }

            await engine.upsert(current, epochs: epochs)
            for account in current where knownConfigs[account.id] != nil {
                markEstablished(account.id, at: epochs[account.id])
            }

            guard let trigger, let epoch, isActiveRun(epoch) else { return }
            let startable = current.map(\.id).filter { accountEpoch[$0] == epochs[$0] }
            admitSupervisors(startable, defaultTrigger: trigger, runEpoch: epoch)

        case .suspend(let id, let operationEpoch):
            guard accountEpoch[id] == operationEpoch else { return }
            await engine.suspend(id, epoch: operationEpoch)
            markEstablished(id, at: operationEpoch)

        case .resetLineage(let id, let revision, let operationEpoch, let epoch):
            guard accountEpoch[id] == operationEpoch else { return }
            await engine.resetLineage(id, revision: revision, epoch: operationEpoch)
            // A second Reconnect while this one was in the pump minted a newer epoch, and this
            // operation no longer speaks for the account. Nothing to unwind: the engine holds
            // the older epoch, every report it makes is stamped with it, and `receive` refuses
            // them until the newer reset lands.
            guard accountEpoch[id] == operationEpoch else { return }
            markEstablished(id, at: operationEpoch)
            updateActivityLease()
            guard let epoch, isActiveRun(epoch) else { return }
            admitSupervisors([id], defaultTrigger: .accountAdded, runEpoch: epoch)

        case .remove(let id, let operationEpoch):
            guard accountEpoch[id] == operationEpoch, knownConfigs[id] == nil else { return }
            await engine.remove(id)
            engineEpoch[id] = nil
            accountEpoch[id] = nil
            settleManualParticipant(id)

        case .stopAll(let drain):
            await engine.stopAll()
            drain.complete()
            updateActivityLease()
        }
    }
}
