import Foundation
import Kit

/// The account now as `qota status` still reads it: none for an account that was never read and has not
/// failed, no more of the account than its id, and the parts of its standing side by side. The command's
/// own files are unchanged while the owner decides what the command prints, and this file alone holds what
/// they read. It goes with `StatusReport.swift`'s use of it. Nothing of the app reads it.
nonisolated extension AccountNow {
    /// None before the first reading that holds a limit, unless the newest asking failed.
    ///
    /// The command takes the sign-in from the account's own row, and says every failed asking after the
    /// newest reading. Of an account that needs a sign-in Kit says each of them too, so it is asked as one.
    init?(readings: [Reading], asked: Asking?, words: TimeWords) {
        guard let id = readings.first?.account ?? asked?.account else { return nil }
        self.init(
            Account(id: id, provider: .anthropic, name: "", order: 0, status: .needsSignIn(failedRevision: nil), identity: nil),
            readings: readings.map { reading in
                SentReading(account: id, at: reading.at, limits: reading.limits.map {
                    SentReading.Limit(kind: $0.kind, used: $0.used.value, resets: $0.resets?.instant)
                })
            },
            asked: asked, words: words)
        if reading == nil, failed == nil { return nil }
    }

    var rows: [Row] { reading?.rows ?? [] }

    var readWords: String? { reading?.words }

    var failed: Failed? {
        switch standing {
        case .failed(let failed): failed
        case .needsSignIn(let failed): failed
        case .read, .waiting, .noLimit: nil
        }
    }
}

/// Whether the account of a reading is the account now's.
nonisolated func == (reading: AccountID?, now: Account?) -> Bool { reading == now?.id }
