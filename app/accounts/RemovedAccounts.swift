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
/// says what is not finished, under the account's hash, and names each old file with the reason.
///
/// What a removal leaves, and why:
///
/// - The record of what Claude Code sessions' work cost. It names no account.
/// - The lists in 1.0.0's two own preferences files, the App Group's and its sandbox container's. They hold ids alone, and
///   the app cannot rewrite them safely: they belong to macOS's preferences service, which does not say when a write fails,
///   and which may put its own copy back over one that was written behind it.
/// - What 1.0.0's files hold of an account that an earlier version of the app removed. No note names it, and nothing tells
///   it from an account that a person added while 1.0.0 was put back.
/// - A banner of 1.0.0's about another account whose text names this one. A banner is withdrawn by its identifier, which
///   carries the account it is about, and no banner's text is searched.
/// - A `catalog.json` of 1.0.0's that names the account and cannot be parsed. It is the list of every account, so it stays
///   whole, and the note of the removal stays with it.
/// - The store's record of the import from 1.0.0, when it says why one of 1.0.0's books did not read. That is rare. The
///   sentence can hold an account's id, and never its name.
@MainActor
public final class RemovedAccounts {
    private let catalog: any AccountCataloging
    /// Nil when the store did not open: then no account can be removed.
    private let store: (recorder: Recorder, history: UsageRecord)?
    private let folders: [(place: DiagFile.Place, folder: URL)]
    private let alerts: AlertDeliverer
    private let log: any RedactingLog
    /// One run at a time, because a run deletes the fresh file that another has not yet put in its place.
    private var run: Task<Void, Never>?

    public init(catalog: any AccountCataloging, store: (recorder: Recorder, history: UsageRecord)?, files: LegacyFiles, alerts: AlertDeliverer,
                log: any RedactingLog) {
        self.catalog = catalog
        self.store = store
        folders = files.placed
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
                for (place, file) in await Self.forget(account, in: folders) {
                    if !file.isDeleted { isDone = false }
                    say(file.isDeleted ? "removal.damaged_book_deleted" : "removal.file_unfinished", account,
                        DiagFile(name: file.name, place: place), reason: file.reason)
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

    /// Takes the account out of the folders, and says which files still name it and which were deleted as damaged. Off the
    /// main actor, because each file is flushed to the disk.
    @concurrent
    private nonisolated static func forget(_ account: AccountID, in folders: [(place: DiagFile.Place, folder: URL)]) async
        -> [(place: DiagFile.Place, file: Recorder.OldFile)] {
        var noted: [(place: DiagFile.Place, file: Recorder.OldFile)] = []
        for (place, folder) in folders {
            // Each failure is noted before the first one is thrown.
            try? Recorder.forget(account, in: folder) { noted.append((place, $0)) }
        }
        return noted
    }

    private func say(_ code: StaticString, _ account: AccountID?, _ file: DiagFile? = nil, reason: String) {
        log.emit(DiagEvent(provider: nil, operation: .removal, outcome: .transient, machineErrorCode: code,
                           accountHash: account.map(redactedAccountHash), file: file, reason: reason))
    }
}
