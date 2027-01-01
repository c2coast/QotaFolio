import Foundation
import OSLog
import Store

public extension UsageRecord {
    /// Opens the store at `file` as a launch does. Where there is none, as on a Mac that the app never ran on, it is made,
    /// and it holds no account.
    ///
    /// A store that does not open, or whose readings do not read, is no store: the answer is nil, the
    /// accounts are unreadable and nothing polls, as for an unreadable list, and the app still starts, so
    /// Uninstall is there to take the folder.
    static func opened(store file: URL, now: @escaping @Sendable () -> Date, log: Logger) async -> (recorder: Recorder, history: UsageRecord)? {
        do {
            let recorder = try Recorder(file: file)
            if let failure = recorder.addressesLeft {
                log.error("The store may still hold an email address or an old row of a removed account, and the next launch tries again: \(String(describing: failure), privacy: .private)")
            }
            return (recorder, try await UsageRecord.open(recorder, now: now, log: log))
        } catch {
            log.error("The store did not open, and the accounts are unreadable: \(String(describing: error), privacy: .private)")
            return nil
        }
    }
}
