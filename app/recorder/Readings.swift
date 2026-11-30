import CryptoKit
import Foundation
internal import GRDB
import Kit

nonisolated extension Recorder {
    /// Where a reading came from. Each raw value is the word the store keeps.
    public enum Source: String, Hashable, Sendable, CaseIterable, Comparable {
        /// 1.0.0's trace, `usage-history.json`: a reading for each second it sampled.
        case legacyHistory
        /// 1.0.0's last poll of each account, `usage-snapshots.json`, whole.
        case legacySnapshot
        /// An asking of this app.
        case poll

        /// Which says more of one poll: the trace kept only some of its limits, and a snapshot or a
        /// poll is the poll whole.
        public static func < (a: Source, b: Source) -> Bool {
            allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
        }
    }

    /// Records one asking: its time, its trigger, how long it took and how it ended, and the
    /// provider's answer whole, kept once for each distinct content. An asking that ended in a
    /// reading adds the reading, recorded when the asking ended. One that ended in no reading adds
    /// no reading and no number, only its reason.
    public func record(_ asking: Asking, answer: Data?) async throws {
        try await db.write { db in
            let hash = try answer.map { bytes in
                let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
                try db.execute(sql: "INSERT INTO answer (hash, bytes) VALUES (?, ?) ON CONFLICT DO NOTHING", arguments: [hash, bytes])
                return hash
            }
            var reading: Int64?, reason: String?
            switch asking.outcome {
            case .reading(let sent):
                reading = try Self.ingest(sent, from: .poll, recordedAt: asking.at.addingTimeInterval(Self.seconds(asking.took)), db).id
            case .noReading(let why):
                reason = why.rawValue
            }
            try db.execute(sql: """
                INSERT INTO asking (account, at, trigger, tookMilliseconds, reading, reason, answer) VALUES (?, ?, ?, ?, ?, ?, ?)
                """, arguments: [asking.account.rawValue, asking.at.timeIntervalSince1970, asking.trigger.rawValue,
                                 Int((Self.seconds(asking.took) * 1000).rounded()), reading, reason, hash])
        }
    }

    /// Every asking of an account, oldest first, each with the reading it ended in or its reason.
    /// Whether an asking moved a limit is `SentReading.movesALimit(from:)` against the reading before it.
    public func askings(of account: AccountID) async throws -> [Asking] {
        try await db.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM asking WHERE account = ? ORDER BY at, id", arguments: [account.rawValue]).map {
                try Self.asking($0, db)
            }
        }
    }

    /// Each account's newest asking: the last recorded at its latest time. The app says from it
    /// whether the account's newest asking brought no reading, and why, after a relaunch as before.
    /// Each is found through the index of an account's askings by time, so a year of askings costs
    /// what a day costs.
    public func newestAskings() async throws -> [Asking] {
        try await db.read(Self.newestAskings)
    }

    static func newestAskings(_ db: Database) throws -> [Asking] {
        try Row.fetchAll(db, sql: """
            SELECT asking.* FROM (SELECT DISTINCT account FROM asking) AS each
            JOIN asking ON asking.id = (
                SELECT id FROM asking AS newest WHERE newest.account = each.account ORDER BY newest.at DESC, newest.id DESC LIMIT 1)
            ORDER BY asking.id
            """).map { try Self.asking($0, db) }
    }

    /// Every asking whose answer the store kept, oldest first, each with the answer's bytes as they came.
    /// An answer two askings were sent comes with each.
    public func answered() async throws -> [(asking: Asking, answer: Data)] {
        try await db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT asking.*, answer.bytes FROM asking JOIN answer ON answer.hash = asking.answer ORDER BY asking.at, asking.id
                """).map { row -> (asking: Asking, answer: Data) in (try Self.asking(row, db), row["bytes"]) }
        }
    }

    static func asking(_ row: Row, _ db: Database) throws -> Asking {
        let outcome: Asking.Outcome = if let id: Int64 = row["reading"] {
            .reading(try Self.readings(db, where: "reading.id = ?", [id])[0].sent)
        } else {
            .noReading(try Self.word(NoReading.self, row["reason"]))
        }
        return Asking(account: AccountID(row["account"]), at: Date(timeIntervalSince1970: row["at"]),
                      trigger: try Self.word(Asking.Trigger.self, row["trigger"]),
                      took: .milliseconds(row["tookMilliseconds"] as Int64), outcome: outcome)
    }

    /// Each account's readings, one for each moment, oldest first; the accounts in the order the
    /// store first heard of them. Where two sources read one account at one moment, the reading that
    /// says more of the poll stands: a poll or a snapshot over the trace. Where one source read it
    /// twice, as two copies of 1.0.0's files can, the limits of both stand, the later ingest's over
    /// the earlier's.
    public func readings() async throws -> [[SentReading]] {
        try await db.read { db in
            var order: [AccountID] = [], by: [AccountID: [Stored]] = [:]
            for stored in try Self.readings(db, where: "1", []) {
                if by[stored.sent.account] == nil { order.append(stored.sent.account) }
                by[stored.sent.account, default: []].append(stored)
            }
            return order.map { Self.folded(by[$0]!) }
        }
    }

    /// Each account's newest reading: what the card shows before the first asking.
    public func newestReadings() async throws -> [SentReading] {
        try await db.read(Self.newestReadings)
    }

    static func newestReadings(_ db: Database) throws -> [SentReading] {
        try Row.fetchAll(db, sql: "SELECT account, MAX(at) AS at FROM reading GROUP BY account ORDER BY MIN(id)").map { row in
            Self.folded(try Self.readings(db, where: "reading.account = ? AND reading.at = ?", [row["account"] as String, row["at"] as Double])).last!
        }
    }

    /// Each account's readings of the week before its newest reading, with the newest reading
    /// before that week which carries the week. That is all the Engine reads to say the week in
    /// force and the poll before it, so the app says each account as it would on the whole history,
    /// at the cost of one week. The accounts in the order the store first heard of them.
    public func recentReadings() async throws -> [[SentReading]] {
        try await db.read { db in
            try Row.fetchAll(db, sql: "SELECT account FROM reading GROUP BY account ORDER BY MIN(id)").map {
                try Self.recentReadings(of: Kit.AccountID($0["account"]), db)
            }
        }
    }

    /// One account's readings, bounded as `recentReadings()` bounds them. Empty for an account the
    /// store holds no reading of.
    public func recentReadings(of account: AccountID) async throws -> [SentReading] {
        try await db.read { db in try Self.recentReadings(of: account, db) }
    }

    /// Removes an account's history: its readings, its askings, and every answer no other asking
    /// points to. An answer can hold the account's email address, so it leaves with the account.
    public func forget(_ account: AccountID) async throws {
        try await db.write { db in
            try db.execute(sql: "DELETE FROM asking WHERE account = ?", arguments: [account.rawValue])
            try db.execute(sql: "DELETE FROM reading WHERE account = ?", arguments: [account.rawValue])
            try db.execute(sql: "DELETE FROM answer WHERE hash NOT IN (SELECT answer FROM asking WHERE answer IS NOT NULL)")
        }
    }

    static let week: TimeInterval = 7 * 86400

    static func recentReadings(of account: AccountID, _ db: Database) throws -> [SentReading] {
        guard let newest = try Double.fetchOne(db, sql: "SELECT MAX(at) FROM reading WHERE account = ?", arguments: [account.rawValue]) else {
            return []
        }
        let weekStart = newest - week
        let before = try Double.fetchOne(db, sql: """
            SELECT MAX(reading.at) FROM reading JOIN readingLimit ON readingLimit.reading = reading.id
            WHERE reading.account = ? AND reading.at < ? AND readingLimit.period = 'week' AND readingLimit.model IS NULL
              AND readingLimit.resets IS NOT NULL
            """, arguments: [account.rawValue, weekStart])
        return folded(try readings(db, where: "reading.account = ? AND reading.at >= ?", [account.rawValue, before ?? weekStart]))
    }

    // MARK: - Ingest and fold

    struct Stored {
        let id: Int64
        let source: Source
        let sent: SentReading
    }

    /// Adds a reading unless the store holds it already: the same account, source, moment and
    /// content. Its limits go in with it, in the order sent: a labelled limit into `labelledLimit`,
    /// every other into `readingLimit`, the one table version 1.4.0 reads.
    static func ingest(_ sent: SentReading, from source: Source, recordedAt: Date, _ db: Database) throws -> (id: Int64, added: Bool) {
        let content = hash(sent)
        let key: StatementArguments = [sent.account.rawValue, source.rawValue, sent.at.timeIntervalSince1970, content]
        if let id = try Int64.fetchOne(db, sql: "SELECT id FROM reading WHERE account = ? AND source = ? AND at = ? AND content = ?", arguments: key) {
            return (id, false)
        }
        let extra = sent.extraUsage
        try db.execute(sql: """
            INSERT INTO reading (account, source, at, content, recordedAt, plan, extraEnabled, extraMonthlyLimit, extraUsedCredits,
                                 extraUtilization, extraCurrency, credits, creditsDollars)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, arguments: key + [recordedAt.timeIntervalSince1970, sent.plan, extra?.isEnabled, extra?.monthlyLimit, extra?.usedCredits,
                                   extra?.utilization, extra?.currency, sent.credits?.count, sent.credits?.dollars])
        let id = db.lastInsertedRowID
        for (position, limit) in sent.limits.enumerated() {
            let (period, seconds) = Self.period(limit.kind.period)
            let (table, column, name): (String, String, String?) = switch limit.kind.scope {
            case .everyModel: ("readingLimit", "model", nil)
            case .model(let model): ("readingLimit", "model", model)
            case .labelled(let label): ("labelledLimit", "label", label)
            }
            try db.execute(sql: """
                INSERT INTO \(table) (reading, position, \(column), period, seconds, used, resets, severity) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [id, position, name, period, seconds, limit.used, limit.resets?.timeIntervalSince1970, limit.severity?.rawValue])
        }
        return (id, true)
    }

    /// The content of a reading, apart from its account, source and moment, as a SHA-256 in hex.
    /// Each number is hashed by its bits, so two readings hash alike only when they are alike.
    ///
    /// A limit the app knows hashes as version 1.4.0 hashed it, so a reading the store holds is never
    /// added twice. A labelled limit leads with the field "label" and then its label. No known limit
    /// can pass for it: its third field is a period, where a known limit's is a number's bits or "-".
    static func hash(_ sent: SentReading) -> String {
        func bits(_ x: Double?) -> String { x.map { String($0.bitPattern, radix: 16) } ?? "-" }
        var fields: [String?] = [sent.plan]
        for limit in sent.limits {
            let (period, seconds) = Self.period(limit.kind.period)
            let scope: [String?] = switch limit.kind.scope {
            case .everyModel: [nil]
            case .model(let model): [model]
            case .labelled(let label): ["label", label]
            }
            fields += scope + [period, bits(seconds), bits(limit.used), bits(limit.resets?.timeIntervalSince1970), limit.severity?.rawValue]
        }
        if let extra = sent.extraUsage {
            fields += ["extra", extra.isEnabled ? "1" : "0", bits(extra.monthlyLimit), bits(extra.usedCredits), bits(extra.utilization), extra.currency]
        }
        if let credits = sent.credits { fields += ["credits", String(credits.count), bits(credits.dollars)] }
        // A field is its length and then its text, so no text can pass for two fields.
        let text = fields.map { $0.map { "\($0.utf8.count):\($0)" } ?? "_" }.joined(separator: ",")
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// One reading for each moment of one account's stored readings.
    static func folded(_ stored: [Stored]) -> [SentReading] {
        let moments = Dictionary(grouping: stored, by: \.sent.at)
        return moments.keys.sorted().map { at in
            let all = moments[at]!
            let best = all.map(\.source).max()!
            let kept = all.filter { $0.source == best }.sorted { $0.id < $1.id }
            guard kept.count > 1, let last = kept.last?.sent else { return kept[0].sent }
            var limits: [SentReading.Limit] = []
            for limit in kept.flatMap(\.sent.limits) {
                if let k = limits.firstIndex(where: { $0.kind == limit.kind }) { limits[k] = limit } else { limits.append(limit) }
            }
            return SentReading(account: last.account, at: at, limits: limits, plan: last.plan, extraUsage: last.extraUsage, credits: last.credits)
        }
    }

    /// The limits of the readings the condition picks, of both tables, each row with its reading's
    /// account and source, and with its model or its label. The condition is on `reading`, and each
    /// table meets the readings inside its own branch, with the arguments given to each branch: SQLite
    /// does not carry a condition into a union, so a limit table joined to the readings outside it is
    /// read whole, and a week of one account would cost every limit the store holds. A store of 1.4.0,
    /// opened to read only, has no table of labelled limits, and so holds none.
    static func limits(where condition: String, _ arguments: StatementArguments, _ db: Database) throws -> (sql: String, arguments: StatementArguments) {
        func branch(_ table: String, _ scope: String) -> String {
            """
            SELECT \(table).reading AS reading, position, \(scope), period, seconds, used, resets, severity, account, source
            FROM \(table) JOIN reading ON reading.id = \(table).reading WHERE \(condition)
            """
        }
        let known = branch("readingLimit", "model, NULL AS label")
        guard try db.tableExists("labelledLimit") else { return (known, arguments) }
        return ("\(known) UNION ALL \(branch("labelledLimit", "NULL AS model, label"))", arguments + arguments)
    }

    /// The kind of a row of `limits(where:_:_:)`.
    static func kind(_ row: Row) -> Limit.Kind {
        let seconds: Double? = row["seconds"]
        let period: Limit.Period = switch row["period"] as String {
        case "week": .week
        case "session": .session
        default: .other(seconds: seconds ?? 0)
        }
        let label: String? = row["label"]
        return label.map { Limit.Kind(label: $0, period: period) } ?? Limit.Kind(model: row["model"], period: period)
    }

    /// Stored readings with their limits, in the order they were stored.
    static func readings(_ db: Database, where condition: String, _ arguments: StatementArguments) throws -> [Stored] {
        var limits: [Int64: [SentReading.Limit]] = [:]
        let picked = try Self.limits(where: condition, arguments, db)
        for row in try Row.fetchAll(db, sql: "\(picked.sql) ORDER BY reading, position", arguments: picked.arguments) {
            let resets: Double? = row["resets"], severity: String? = row["severity"]
            limits[row["reading"], default: []].append(SentReading.Limit(
                kind: kind(row), used: row["used"], resets: resets.map(Date.init(timeIntervalSince1970:)),
                severity: try severity.map { try word(SentReading.Severity.self, $0) }))
        }
        return try Row.fetchAll(db, sql: "SELECT * FROM reading WHERE \(condition) ORDER BY id", arguments: arguments).map { row in
            let id: Int64 = row["id"]
            let enabled: Bool? = row["extraEnabled"], credits: Int? = row["credits"]
            let sent = SentReading(
                account: AccountID(row["account"]), at: Date(timeIntervalSince1970: row["at"]), limits: limits[id] ?? [], plan: row["plan"],
                extraUsage: enabled.map { .init(isEnabled: $0, monthlyLimit: row["extraMonthlyLimit"], usedCredits: row["extraUsedCredits"],
                                                utilization: row["extraUtilization"], currency: row["extraCurrency"]) },
                credits: credits.map { .init(count: $0, dollars: row["creditsDollars"]) })
            return Stored(id: id, source: try word(Source.self, row["source"]), sent: sent)
        }
    }

    static func period(_ period: Limit.Period) -> (String, Double?) {
        switch period {
        case .week: ("week", nil)
        case .session: ("session", nil)
        case .other(let seconds): ("other", seconds)
        }
    }

    static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }
}
