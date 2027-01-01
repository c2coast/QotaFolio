import Foundation
import Kit

/// The reader of the frozen record, `fixtures/usage-history.json`, for the tests of Kit and of the graph and for
/// `tools/forecast`, which compile this file. The head of `Record.swift` says what the record is.
///
/// The file is in the form that version 1.0.0 kept its history in, and it stays in it, because the prototype that the Engine
/// is held to read it so. The app reads no such file.
///
/// The form keeps the samples of each limit apart, here a week and Fable's week, each amount in hundredths of a percent, and
/// of the resets only the one of the week now open. So the reset of a sample is rebuilt: the open week's, to its minute,
/// moved back a whole week at a time until the sample falls inside its week.
nonisolated enum FrozenRecord {
    /// One array for each account, in the file's order: a reading for each second that was sampled, in time order, with the
    /// limits sampled at it.
    static func readings(_ file: Data) throws -> [[SentReading]] {
        try JSONDecoder().decode(Form.self, from: file).accounts.map { account in
            var limits: [Int: [SentReading.Limit]] = [:]
            for window in account.windows {
                for (at, hundredths) in zip(window.sampleTimes, window.sampleUsedBasisPoints) {
                    limits[at, default: []].append(SentReading.Limit(kind: Limit.Kind(model: window.scope, period: .week),
                                                                     used: Double(hundredths) / 100, resets: window.reset(inForceAt: at)))
                }
            }
            return limits.sorted { $0.key < $1.key }.map { at, limits in
                SentReading(account: AccountID(account.account.rawValue), at: Date(timeIntervalSince1970: TimeInterval(at)), limits: limits)
            }
        }
    }

    private struct Form: Decodable {
        let accounts: [Account]

        struct Account: Decodable {
            let account: ID
            let windows: [Window]
        }

        struct ID: Decodable { let rawValue: String }

        struct Window: Decodable {
            /// The model a limit counts, absent for the week of every model.
            let scope: String?
            let sampleTimes: [Int]
            let sampleUsedBasisPoints: [Int]
            let currentResetsAt: Int

            func reset(inForceAt at: Int) -> Date {
                let week: TimeInterval = 7 * 86400
                var reset = ResetTime(Date(timeIntervalSince1970: TimeInterval(currentResetsAt))).instant
                while reset.timeIntervalSince1970 - week > TimeInterval(at) { reset -= week }
                return reset
            }
        }
    }
}
