import Foundation
import OSLog
import QotaFolioCore
import Store

public extension UsageRecord {
    /// Opens the store at `file` as a launch does and, until a migration from version 1.0.0 has
    /// finished, carries 1.0.0's files into it from `legacy`, where they stay. On the Mac `legacy` is
    /// the App Group's folder, and on the stage it is the recording's. A migration that fails changes
    /// nothing and is tried again at the next launch. In the launch it failed in, there is no store,
    /// whatever the store kept of the run: a run that could not even write that it began would
    /// otherwise read as a store that never held an account.
    ///
    /// A store that does not open, or whose readings do not read, is no store either: the answer is
    /// nil, the accounts are unreadable and nothing polls, as for an unreadable list, and the app
    /// still starts, so Remove My Data is there to take the folder.
    static func opened(store file: URL, legacy: URL, now: @escaping @Sendable () -> Date, log: Logger) async
        -> (recorder: Recorder, history: UsageRecord)? {
        do {
            let recorder = try Recorder(file: file)
            if try await !recorder.migrations().contains(where: { $0.outcome == .carried }) {
                do {
                    let carried = try await recorder.migrate(from: [legacy], at: now())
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
            return (recorder, try await UsageRecord.open(recorder, now: now, log: log))
        } catch {
            log.error("The store did not open, and the accounts are unreadable: \(String(describing: error), privacy: .private)")
            return nil
        }
    }
}
