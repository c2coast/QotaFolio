import Foundation
import Kit

/// Version 1.0.0's two books of usage, read into each account's readings: the trace,
/// `usage-history.json`, and the last poll of each account, `usage-snapshots.json`.
///
/// A pure function of the books' bytes: the caller reads the files, or encodes the books it holds
/// in memory as the files are, so the app, `qota` and `tools/forecast` read the same readings.
///
/// The trace keeps each limit's samples and the reset time of the occurrence now open, and not
/// the reset in force at each sample. So that reset is rebuilt here, as the forecast's method
/// rebuilds it. A week's reset is moved back a whole week at a time from its minute until the
/// sample falls inside its week. Occurrences of any other period do not run back to back, so a
/// sample before the open one has the reset of the completed occurrence it fell in, and none
/// outside every one.
///
/// A reading joins the samples of one second. Version 1.0.0 spaces each limit's samples on its own,
/// so a model's week missed by one poll is sampled at other seconds than the week from then on.
/// Each reading keeps the limits sampled at its time, and the Engine reads the model's week from
/// the readings that carry it.
///
/// The trace keeps a week's sample a quarter-hour after the last at most, so it usually lacks the
/// newest poll, or keeps only the limits of shorter periods from it. The snapshot is that poll whole,
/// with each reset as the provider sent it. It is the last reading when it is newer than the trace,
/// and it takes the place of the trace's last reading when the two are of the same second.
///
/// Nonisolated, because the app's history writer reads its books through it off the main actor.
public nonisolated enum LegacyHistory {
    public struct Unreadable: Error, CustomStringConvertible {
        public let description: String
    }

    /// One array for each account, each in time order: the trace's accounts in its order, then any
    /// account only the snapshots hold. With no snapshots, the trace alone, and with no trace, the
    /// snapshots alone.
    public static func readings(history: Data?, snapshots: Data?) throws -> [[Reading]] {
        try joined(trace: history.map(trace) ?? [], snapshots: snapshots.map(self.snapshots) ?? []).map { $0.map(\.reading) }
    }

    /// The trace alone: one reading for each second the trace sampled, each with the limits sampled
    /// then and the reset rebuilt. One array for each account, in the trace's order.
    public static func trace(_ history: Data) throws -> [[SentReading]] {
        try decode(TraceBook.self, history, "a usage history").accounts.map(trace).filter { !$0.isEmpty }
    }

    /// The snapshots alone: each account's last poll whole, with each limit's severity, the plan, the
    /// extra usage and the credits.
    public static func snapshots(_ snapshots: Data) throws -> [SentReading] {
        try decode(SnapshotBook.self, snapshots, "a snapshot book").accounts.map { try $0.reading() }
    }

    /// Each snapshot joined to its account's trace: it is the last reading when it is newer, and it
    /// takes the place of the trace's last reading when the two are of the same second.
    public static func joined(trace: [[SentReading]], snapshots: [SentReading]) -> [[SentReading]] {
        var accounts = trace
        for newest in snapshots {
            if let k = accounts.firstIndex(where: { $0[0].account == newest.account }) {
                let last = accounts[k].count - 1
                if newest.at > accounts[k][last].at { accounts[k].append(newest) }
                if newest.at == accounts[k][last].at { accounts[k][last] = newest }
            } else {
                accounts.append([newest])
            }
        }
        return accounts
    }

    private static func decode<Book: Decodable & Versioned>(_ type: Book.Type, _ data: Data, _ what: String) throws -> Book {
        let book: Book
        do {
            book = try JSONDecoder().decode(Book.self, from: data)
        } catch {
            throw Unreadable(description: "not \(what) of version 1.0.0: \(error)")
        }
        guard book.schemaVersion == 1 else {
            throw Unreadable(description: "\(what) of schema version \(book.schemaVersion); version 1.0.0 wrote 1")
        }
        return book
    }

    private static func trace(_ account: TraceBook.Account) throws -> [SentReading] {
        let id = AccountID(account.account.rawValue)
        var limits: [Int: [SentReading.Limit]] = [:]
        for window in account.windows {
            guard window.sampleTimes.count == window.sampleUsedBasisPoints.count else {
                throw Unreadable(description: "\(id.rawValue) \(window.key): times and amounts differ in number")
            }
            for (t, basisPoints) in zip(window.sampleTimes, window.sampleUsedBasisPoints) {
                guard (0...10_000).contains(basisPoints) else {
                    throw Unreadable(description: "\(id.rawValue) \(window.key) at \(t): \(basisPoints) is not 0 to 10000")
                }
                limits[t, default: []].append(SentReading.Limit(kind: window.period.kind(window.scope), used: Double(basisPoints) / 100,
                                                                resets: window.reset(inForceAt: t)))
            }
        }
        return limits.keys.sorted().map { t in
            SentReading(account: id, at: Date(timeIntervalSince1970: TimeInterval(t)), limits: limits[t]!)
        }
    }
}

private nonisolated let week: TimeInterval = 7 * 86400

private nonisolated protocol Versioned {
    var schemaVersion: Int { get }
}

private nonisolated struct ID: Decodable { let rawValue: String }

/// A limit's period as version 1.0.0 encodes it: `{"weekly":{}}`, `{"session":{}}` or
/// `{"other":{"seconds":n}}`.
private nonisolated enum Period: Decodable {
    case weekly
    case session
    case other(seconds: Double)

    func kind(_ scope: String?) -> Limit.Kind {
        switch self {
        case .weekly: Limit.Kind(model: scope, period: .week)
        case .session: Limit.Kind(model: scope, period: .session)
        case .other(let seconds): Limit.Kind(model: scope, period: .other(seconds: seconds))
        }
    }
}

private nonisolated struct TraceBook: Decodable, Versioned {
    let schemaVersion: Int
    let accounts: [Account]

    struct Account: Decodable {
        let account: ID
        let windows: [Window]
    }

    struct Window: Decodable {
        let key: String
        /// The model a limit counts, absent for a limit on every model.
        let scope: String?
        let period: Period
        let sampleTimes: [Int]
        let sampleUsedBasisPoints: [Int]
        let currentOpenedAt: Int
        let currentResetsAt: Int?
        let completed: [Completed]?

        /// An occurrence that has ended: from its open to the reset it ended at.
        struct Completed: Decodable {
            let openedAt: Int
            let closedAt: Int
        }

        /// The reset rebuilt, to the minute. The trace never kept the reset each sample was sent
        /// with, and the provider moves the second of one reset from poll to poll, so the second of
        /// a rebuilt reset says nothing, and two copies of the trace rebuild one sample alike.
        func reset(inForceAt t: Int) -> Date? {
            func at(_ seconds: Int) -> Date { ResetTime(Date(timeIntervalSince1970: TimeInterval(seconds))).instant }
            guard case .weekly = period else {
                if let current = currentResetsAt, t >= currentOpenedAt { return at(current) }
                return completed?.first { $0.openedAt <= t && t < $0.closedAt }.map { at($0.closedAt) }
            }
            guard let current = currentResetsAt else { return nil }
            var r = at(current)
            while r.timeIntervalSince1970 - week > TimeInterval(t) { r -= week }
            return r
        }
    }
}

private nonisolated struct SnapshotBook: Decodable, Versioned {
    let schemaVersion: Int
    let accounts: [Snapshot]

    /// The last successful poll of one account, whole, as the provider answered it.
    struct Snapshot: Decodable {
        let account: ID
        let fetchedAt: Int
        let planName: String?
        let readings: [Entry]
        let extraUsage: Extra?
        let credits: Credits?

        /// One limit as the provider answered it.
        struct Entry: Decodable {
            let scope: String?
            let period: Period
            let usedPercent: Double
            let resetsAt: Int?
            let severity: String?
        }

        struct Extra: Decodable {
            let isEnabled: Bool
            let monthlyLimit: Double?
            let usedCredits: Double
            let utilization: Double?
            let currency: String?
        }

        struct Credits: Decodable {
            let count: Int
            let dollars: Double?
        }

        /// The poll whole, each amount and reset as it was sent.
        func reading() throws -> SentReading {
            let id = AccountID(account.rawValue)
            let limits = try readings.map { entry in
                let severity = try entry.severity.map { word in
                    guard let severity = SentReading.Severity(rawValue: word) else {
                        throw LegacyHistory.Unreadable(description: "\(id.rawValue) snapshot: \(word) is not a severity")
                    }
                    return severity
                }
                return SentReading.Limit(kind: entry.period.kind(entry.scope), used: entry.usedPercent,
                                         resets: entry.resetsAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }, severity: severity)
            }
            return SentReading(
                account: id, at: Date(timeIntervalSince1970: TimeInterval(fetchedAt)), limits: limits, plan: planName,
                extraUsage: extraUsage.map { .init(isEnabled: $0.isEnabled, monthlyLimit: $0.monthlyLimit, usedCredits: $0.usedCredits,
                                                   utilization: $0.utilization, currency: $0.currency) },
                credits: credits.map { .init(count: $0.count, dollars: $0.dollars) })
        }
    }
}
