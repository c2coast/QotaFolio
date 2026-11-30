import Foundation
import Kit
import QotaFolioCore
import QotaFolioKit

/// A scenario's accounts and askings in the store of the lab's own lane, so `qota` reads them as it
/// reads the app's.
public enum FixtureHistoryStore {
    /// Each account's askings, oldest first, as the app would have recorded a scenario's states:
    /// every poll a scheduled asking that ended in its reading, and for an account whose poll status
    /// is a failure, one more asking at its last attempt that ended in the failure's reason. The
    /// lab's store and its panel read the same askings, so the panel and `qota` say the same.
    public static func askings(polls: [QotaFolioModel.AccountID: [UsageSnapshot]],
                               statuses: [QotaFolioModel.AccountID: AccountPollStatus]) -> [QotaFolioModel.AccountID: [Asking]] {
        var askings: [QotaFolioModel.AccountID: [Asking]] = [:]
        for (id, polls) in polls {
            askings[id] = polls.compactMap { Asking(account: id, at: $0.fetchedAt, trigger: .scheduled, took: .zero, reading: SentReading($0, of: id), phase: .current) }
        }
        for (id, status) in statuses {
            guard let at = status.lastAttemptAt,
                  let failed = Asking(account: id, at: at, trigger: .scheduled, took: .zero, reading: nil, phase: status.phase)
            else { continue }
            askings[id, default: []].append(failed)
            askings[id]!.sort { $0.at < $1.at }
        }
        return askings
    }

    /// The accounts replace the store's. Each account's askings, `askings(polls:statuses:)`, go in
    /// after its earlier history is removed, so a second launch of the lab writes the same store.
    public static func write(accounts: [AccountConfig], polls: [QotaFolioModel.AccountID: [UsageSnapshot]],
                             statuses: [QotaFolioModel.AccountID: AccountPollStatus], to file: URL) async throws {
        let recorder = try Recorder(file: file)
        try await recorder.setAccounts(accounts.map { Kit.Account($0) })
        for (id, askings) in askings(polls: polls, statuses: statuses).sorted(by: { $0.key.rawValue.uuidString < $1.key.rawValue.uuidString }) {
            try await recorder.forget(Kit.AccountID(id))
            for asking in askings { try await recorder.record(asking, answer: nil) }
        }
        try recorder.close()
    }
}

/// A scenario's poll as the sent reading the app records: every limit as the snapshot holds it. The lab
/// writes its scenarios as the old tree's snapshots, and only it reads one into a sent reading.
extension SentReading {
    init(_ snapshot: UsageSnapshot, of account: QotaFolioModel.AccountID) {
        self.init(
            account: Kit.AccountID(account), at: snapshot.fetchedAt,
            limits: snapshot.readings.map { reading in
                let period: Kit.Limit.Period = switch reading.period {
                case .session: .session
                case .weekly: .week
                case .other(let seconds): .other(seconds: seconds)
                }
                let severity: SentReading.Severity? = reading.window.severity.map {
                    switch $0 {
                    case .normal: .normal
                    case .warning: .warning
                    case .critical: .critical
                    }
                }
                return SentReading.Limit(kind: Kit.Limit.Kind(model: reading.scope, period: period), used: reading.window.usedPercent,
                                         resets: reading.window.resetsAt, severity: severity)
            },
            plan: snapshot.planName,
            extraUsage: snapshot.extraUsage.map {
                .init(isEnabled: $0.isEnabled, monthlyLimit: $0.monthlyLimit, usedCredits: $0.usedCredits, utilization: $0.utilization, currency: $0.currency)
            },
            credits: snapshot.credits.map { .init(count: $0.count, dollars: $0.dollars) })
    }
}
