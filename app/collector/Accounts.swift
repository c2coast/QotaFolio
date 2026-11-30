import Foundation
import QotaFolioCore

@MainActor extension AccountsStore {
    // MARK: - Account set

    public func reconcile(
        accounts: [AccountConfig],
        reauthenticated: [AccountID: CredentialRevision]
    ) {
        let incoming = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        precondition(incoming.count == accounts.count, "duplicate account IDs in polling reconcile")
        let epoch = activeEpoch

        let removed = Set(knownConfigs.keys).subtracting(incoming.keys)
        for id in stableIDs(removed) {
            let operationEpoch = mintAccountEpoch(for: id)
            retireSupervisor(id)
            pendingAttention[id] = nil
            pendingNextAttemptDeadline[id] = nil
            snapshots[id] = nil
            history?.forget(id)
            pollStatus[id] = nil
            lastReport[id] = nil
            engineEpoch[id] = nil
            deferredManualAccounts.remove(id)
            ops.yield(.remove(id, accountEpoch: operationEpoch))
        }

        for account in accounts {
            guard let previous = knownConfigs[account.id] else {
                let operationEpoch = mintAccountEpoch(for: account.id)
                ops.yield(
                    .upsert(
                        [account],
                        accountEpochs: [account.id: operationEpoch],
                        startWith: isRunning ? .accountAdded : nil,
                        epoch: epoch
                    )
                )
                continue
            }

            precondition(
                previous.provider == account.provider,
                "provider changes require remove and add with a fresh account ID"
            )

            if let revision = reauthenticated[account.id] {
                let operationEpoch = mintAccountEpoch(for: account.id)
                // The old grant's number goes here, at the instant the epoch is minted, not
                // when the engine gets round to saying so. This is the whole of "a Reconnect
                // never shows the old grant's number": there is no window in which the panel
                // still holds it, and no queue of pending resets to keep in step.
                //
                // History leaves with it. The row now points at a different grant, and
                // splicing two accounts' usage into one line would read as a burn rate that
                // nobody could see was wrong.
                snapshots[account.id] = nil
                history?.forget(account.id)
                retireSupervisor(account.id)
                pendingAttention[account.id] = nil
                ops.yield(
                    .resetLineage(
                        account.id,
                        revision,
                        accountEpoch: operationEpoch,
                        epoch: epoch
                    )
                )
                continue
            }

            if case .connected = previous.authorizationState,
               case .needsReauthentication = account.authorizationState
            {
                let operationEpoch = mintAccountEpoch(for: account.id)
                deferredManualAccounts.remove(account.id)
                retireSupervisor(account.id)
                pendingAttention[account.id] = nil
                ops.yield(.suspend(account.id, accountEpoch: operationEpoch))
            }
        }

        knownConfigs = incoming
        completeManualCycleIfReady()
        updateActivityLease()
    }
}
