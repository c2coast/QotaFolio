import Foundation
import OSLog
import Store

/// The folder of version 1.0.0's files that a launch reads, and whose it is, which says whether the app may change it.
/// The Mac's own comes with the older folder of the builds before 1.0.0, which a launch never reads into the store.
/// What the app changes in the two is in `app/recorder/LegacyFolders.swift`: each opening takes the email addresses out, and
/// `RemovedAccounts` takes a removed account out.
public nonisolated enum LegacyFiles: Sendable {
    /// The folder 1.0.0 left on this Mac, in the App Group's container, and `earlier`, the folder in the sandbox
    /// container that the builds before 1.0.0 left.
    case left(URL, earlier: URL)
    /// A recording's, which the stage plays. It is a tracked folder of the repository, so it is only read.
    case recorded(URL)

    var folder: URL {
        switch self {
        case .left(let folder, _), .recorded(let folder): folder
        }
    }

    /// The folders that the app may change.
    var ours: [URL] {
        switch self {
        case .left(let folder, let earlier): [folder, earlier]
        case .recorded: []
        }
    }

    /// The same folders, each with the place that the log calls it by.
    var placed: [(place: DiagFile.Place, folder: URL)] {
        Array(zip([.appGroup, .sandbox], ours))
    }
}

public extension UsageRecord {
    /// Opens the store at `file` as a launch does and, until a migration from version 1.0.0 has
    /// finished, carries 1.0.0's files into it from `legacy`, where they stay. Once one has finished,
    /// each opening takes the email addresses out of the catalogs that 1.0.0 and the builds before it left
    /// on the Mac. A catalog that could not be written now is tried again at the next launch, and does not
    /// stop the other. A migration that fails changes nothing and is tried again at the next launch. In the
    /// launch it failed in, there is no store,
    /// whatever the store kept of the run: a run that could not even write that it began would
    /// otherwise read as a store that never held an account.
    ///
    /// A store that does not open, or whose readings do not read, is no store either: the answer is
    /// nil, the accounts are unreadable and nothing polls, as for an unreadable list, and the app
    /// still starts, so Uninstall is there to take the folder.
    static func opened(store file: URL, legacy: LegacyFiles, now: @escaping @Sendable () -> Date, log: Logger) async
        -> (recorder: Recorder, history: UsageRecord)? {
        do {
            let recorder = try Recorder(file: file)
            if let failure = recorder.addressesLeft {
                log.error("The store may still hold an email address or an old row of a removed account, and the next launch tries again: \(String(describing: failure), privacy: .private)")
            }
            if try await !recorder.migrations().contains(where: { $0.outcome == .carried }) {
                do {
                    let carried = try await recorder.migrate(from: [legacy.folder], at: now())
                    let readings = carried.readings.map(\.added).reduce(0, +)
                    log.notice("The history of 1.0.0 is carried: \(carried.accounts.count, privacy: .public) accounts, \(readings, privacy: .public) readings.")
                    if !carried.unread.isEmpty {
                        log.error("Some of 1.0.0's history did not read and was left out: \(carried.unread.joined(separator: "; "), privacy: .private)")
                    }
                } catch {
                    log.error("The history of 1.0.0 was not carried, and the next launch tries again: \(String(describing: error), privacy: .private)")
                    return nil
                }
            }
            for folder in legacy.ours {
                do {
                    try Recorder.forgetAddresses(in: folder)
                } catch {
                    log.error("An earlier version's catalog may still hold an email address, and the next launch tries again: \(String(describing: error), privacy: .private)")
                }
            }
            return (recorder, try await UsageRecord.open(recorder, now: now, log: log))
        } catch {
            log.error("The store did not open, and the accounts are unreadable: \(String(describing: error), privacy: .private)")
            return nil
        }
    }
}
