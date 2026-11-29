import Foundation
import Kit
import QotaFolioModel

/// What `qota status` prints, decided from the store and nothing else.
///
/// Who, in what order and under what name comes from the store's accounts, and the plan and the
/// time of each account's newest poll from its readings, as `SurfaceReading` reads them. What each account
/// says comes from Kit: its readings and its newest asking, read from the store as the app reads them,
/// said at the moment the command runs as `AccountNow`. So each row is the card's row, and the reason an
/// asking brought no reading the card's sentence, word for word.
nonisolated enum StatusReport {
    /// The document `--json` prints.
    struct Document: Codable, Equatable, Sendable {
        struct Row: Codable, Equatable, Sendable {
            /// "Weekly", "Fable", "Session".
            let title: String
            /// What the newest reading read. Absent once the limit's reset has passed.
            let usedPercent: Double?
            let resetsAt: Date?
            /// The verdict in a few words, "runs out around Thu 19:15", for the week and the
            /// model's week.
            let verdict: String?
            /// The row in one line, as the text form prints it.
            let said: String
        }

        struct Account: Codable, Equatable, Sendable {
            /// The account's UUID as a plain string — a shell script's `jq` should not have to
            /// know that the app's own files spell it as an object.
            let id: String
            let name: String
            let provider: AccountProvider
            let plan: String?
            let order: Int
            let needsSignIn: Bool
            let observedAt: Date?
            /// Why the newest asking brought no reading. Absent while the newest asking read.
            let noReading: Failed?
            let rows: [Row]
        }

        struct Failed: Codable, Equatable, Sendable {
            /// The stable word of the reason, as the store keeps it: "rateLimited", "unavailable",
            /// "unreadableAnswer", "signInRefused", "needsSignIn", "signInUnreadable",
            /// "keychainUnavailable" or "misconfigured".
            let reason: String
            /// When the asking was made.
            let at: Date
            /// The sentence, as the text form prints it.
            let said: String
        }

        let schemaVersion: Int
        let generatedAt: Date?
        let accounts: [Account]
    }

    static let schemaVersion = 2

    /// Each account the reading holds, with what Kit says of it now. None for an account with no
    /// reading yet whose newest asking did not fail.
    static func said(_ reading: SurfaceReading, _ readings: [[Reading]], _ askings: [Asking], words: TimeWords) -> [(SurfaceAccount, AccountNow?)] {
        reading.accounts.map { account in
            let id = Kit.AccountID(account.id.rawValue.uuidString)
            let own = readings.first { $0.first?.account == id } ?? []
            return (account, AccountNow(readings: own, asked: askings.first { $0.account == id }, words: words))
        }
    }

    static func document(_ accounts: [(SurfaceAccount, AccountNow?)], newest: [[Reading]], observedAt: Date?) -> Document {
        Document(
            schemaVersion: schemaVersion,
            generatedAt: observedAt,
            accounts: accounts.map { account, now in
                let last = newest.first { $0.first?.account == now?.account }?.last
                return Document.Account(
                    id: account.id.rawValue.uuidString,
                    name: account.name,
                    provider: account.provider,
                    plan: account.planName,
                    order: account.order,
                    needsSignIn: account.needsSignIn,
                    observedAt: account.observedAt,
                    noReading: now?.failed.map { Document.Failed(reason: $0.reason.rawValue, at: $0.at, said: $0.sentence) },
                    rows: (now?.rows ?? []).map { row in
                        let read: AccountNow.Row.Read? = if case .read(let read) = row.state { read } else { nil }
                        return Document.Row(
                            title: row.title,
                            usedPercent: read?.used.value,
                            resetsAt: last?.limit(row.limit)?.resets?.instant,
                            verdict: read?.verdict,
                            said: row.spoken
                        )
                    }
                )
            }
        )
    }

    static func json(_ document: Document) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(document), let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    /// The human form: one block per account, one line per limit, a footer with the age.
    static func text(_ accounts: [(SurfaceAccount, AccountNow?)], observedAt: Date?, words: TimeWords) -> String {
        var lines: [String] = []
        for (account, now) in accounts {
            var heading = account.name + " (" + providerName(account.provider)
            if let plan = account.planName, !plan.isEmpty { heading += " · " + plan }
            heading += ")"
            lines.append(heading)
            if let now {
                lines += now.rows.map { "  " + $0.spoken }
                if let failed = now.failed {
                    lines.append("  " + failed.sentence)
                } else if account.needsSignIn, let read = now.readWords {
                    lines.append("  needs sign-in — the numbers above are the last known, of \(read)")
                }
            } else {
                lines.append("  " + stateLine(account.level))
            }
            lines.append("")
        }
        if let observedAt {
            lines.append("Updated \(words.day(observedAt)) (\(age(of: observedAt, now: words.now)))")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Pieces

    static func providerName(_ provider: AccountProvider) -> String {
        switch provider {
        case .anthropic: "Claude"
        case .openai: "ChatGPT"
        }
    }

    static func stateLine(_ level: AccountLevel) -> String {
        switch level.state {
        case .noReading(.needsSignIn): "needs sign-in"
        case .noReading(.waitingForFirstReading): "waiting for its first reading"
        case .noReading(.setupIssue): "setup issue"
        case .noReading(.unavailable): "no reading"
        case .reading, .low, .spent: "no limits reported"
        }
    }

    static func age(of date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "just now" }
        if seconds < 3_600 { return "\(seconds / 60) min ago" }
        if seconds < 86_400 { return "\(seconds / 3_600) h ago" }
        return "\(seconds / 86_400) d ago"
    }
}
