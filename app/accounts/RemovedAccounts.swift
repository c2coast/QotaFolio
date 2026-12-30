import Foundation
import Kit
import Store

/// What this Mac still holds of an account once a person has removed it, and the one place that takes it away: its usage
/// history in the store, the folders of files that version 1.0.0 and the builds before it left, the alerts that the system
/// still lists, and the two lists of the preferences that `AlertDeliverer` keeps. The list of hidden accounts follows the
/// catalog by itself.
///
/// The write of the list drops the row and notes the removal in the store. `finish()` works through those notes, the
/// history first. The removal calls it once the list is written, the quit calls it again, and the next launch does once
/// more. An account's note is cleared when nothing here failed for it, so a full disk or a folder that cannot be written
/// costs the removal nothing and is tried again. The person is told nothing, because for him the account is gone. The log
/// says what is not finished, under the account's hash.
///
/// Left on purpose: the record of what Claude Code work cost, which names no account, and the lists of ids in 1.0.0's two
/// own preferences files, the App Group's and its sandbox container's. An id whose entry in the catalog is gone names
/// nothing. Those files belong to macOS's preferences service, which does not say when a write fails, and which may put
/// its own copy back over one that was written behind it.
@MainActor
public final class RemovedAccounts {
    private let catalog: any AccountCataloging
    /// Nil when the store did not open: then no account can be removed.
    private let store: (recorder: Recorder, history: UsageRecord)?
    private let folders: [URL]
    private let alerts: AlertDeliverer
    private let log: any RedactingLog
    /// One run at a time, because a run deletes the fresh file that another has not yet put in its place.
    private var run: Task<Void, Never>?

    public init(catalog: any AccountCataloging, store: (recorder: Recorder, history: UsageRecord)?, files: LegacyFiles, alerts: AlertDeliverer,
                log: any RedactingLog) {
        self.catalog = catalog
        self.store = store
        folders = files.ours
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
                    say("removal.history_unfinished", account)
                }
                if await !Self.forget(account, in: folders) {
                    isDone = false
                    say("removal.files_unfinished", account)
                }
                await alerts.forget(account)
                guard isDone else { continue }
                // An asking made before the removal can still wait to be recorded, and only the note refuses it.
                await store.history.settled()
                try await store.recorder.finishRemoval(of: account)
            }
        } catch {
            say("removal.store_unfinished", nil)
        }
    }

    /// Whether no folder names the account any more. Off the main actor, because each file is flushed to the disk.
    @concurrent
    private nonisolated static func forget(_ account: AccountID, in folders: [URL]) async -> Bool {
        var isDone = true
        for folder in folders {
            do { try Recorder.forget(account, in: folder) } catch { isDone = false }
        }
        return isDone
    }

    private func say(_ code: StaticString, _ account: AccountID?) {
        log.emit(DiagEvent(provider: nil, operation: .removal, outcome: .transient, machineErrorCode: code,
                           accountHash: account.map(redactedAccountHash)))
    }
}
