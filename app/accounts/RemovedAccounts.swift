import Foundation
import Kit
import Store

/// What this Mac still holds of an account once a person has removed it, and the one place that takes it away: its usage
/// history in the store, the alerts that the system still lists, and the two lists of the preferences that
/// `AlertDeliverer` keeps. The list of hidden accounts follows the catalog by itself.
///
/// The write of the list drops the row and notes the removal in the store. `finish()` works through those notes, the
/// history first. The removal calls it once the list is written, the quit calls it again, and the next launch does once
/// more. An account's note is cleared when its history is deleted, so a full disk costs the removal nothing and is tried
/// again. The person is told nothing, because for him the account is gone. The log says what is not finished, under the
/// account's hash, and why.
///
/// What a removal leaves, and why:
///
/// - The record of what Claude Code sessions' work cost. It names no account.
/// - The files that version 1.0.0 left in folders of its own, with what it read of the account. The app neither reads nor
///   changes them. Uninstall deletes them.
@MainActor
public final class RemovedAccounts {
    private let catalog: any AccountCataloging
    /// Nil when the store did not open: then no account can be removed.
    private let store: (recorder: Recorder, history: UsageRecord)?
    private let alerts: AlertDeliverer
    private let log: any RedactingLog
    /// One run at a time, so that the quit's own run waits for the one under way and then tries what that one left.
    private var run: Task<Void, Never>?

    public init(catalog: any AccountCataloging, store: (recorder: Recorder, history: UsageRecord)?, alerts: AlertDeliverer, log: any RedactingLog) {
        self.catalog = catalog
        self.store = store
        self.alerts = alerts
        self.log = log
    }

    /// Finishes every removal that the store has a note of, after a run that is under way. Only on a list that reads, as
    /// the launch's sweep of the Keychain: on one that is missing or unreadable it does nothing.
    public func finish() async {
        let previous = run
        let next = Task {
            await previous?.value
            await finishNoted()
        }
        run = next
        await next.value
    }

    private func finishNoted() async {
        guard catalog.loadState == .loaded, let store else { return }
        do {
            for account in try await store.recorder.unfinishedRemovals() {
                var isDone = true
                do {
                    try await store.recorder.forget(account)
                } catch {
                    isDone = false
                    say("removal.history_unfinished", account, reason: Recorder.reason(error))
                }
                await alerts.forget(account)
                guard isDone else { continue }
                // An asking made before the removal can still wait to be recorded, and only the note refuses it.
                await store.history.settled()
                try await store.recorder.finishRemoval(of: account)
            }
        } catch {
            say("removal.store_unfinished", nil, reason: Recorder.reason(error))
        }
    }

    private func say(_ code: StaticString, _ account: AccountID?, reason: String) {
        log.emit(DiagEvent(provider: nil, operation: .removal, outcome: .transient, machineErrorCode: code,
                           accountHash: account.map(redactedAccountHash), reason: reason))
    }
}
