import Foundation
internal import GRDB
import Kit

nonisolated extension Recorder {
    /// The record of work since a moment: the minutes of `spend` that start then or later, the runs of `agentRun` that
    /// ended then or later, and each account's readings from then on, one for each moment as `recentReadings()` folds
    /// them, but in tenths of a percent where the kept answer holds tenths of the same percent. An account with no reading
    /// in that time has no list, and nor has one whose removal is noted. A store that an earlier version wrote, opened to
    /// read only, has no record of work, so its spend and its runs are empty.
    public func work(since start: Date) async throws -> WorkRecord {
        try await db.read { db in try Self.work(since: start, db) }
    }

    static func work(since start: Date, _ db: Database) throws -> WorkRecord {
        WorkRecord(spend: try spentMinutes(since: start, db), runs: try agentRuns(since: start, db), readings: try readingLists(since: start, db))
    }

    private static func spentMinutes(since start: Date, _ db: Database) throws -> [SpentMinute] {
        guard try db.tableExists("spend") else { return [] }
        // The first whole minute at or after the start, as a number the primary key can be searched by.
        let first = Int64((start.timeIntervalSince1970 / 60).rounded(.up))
        return try Row.fetchAll(db, sql: "SELECT * FROM spend WHERE minute >= ? ORDER BY minute, week, model", arguments: [first]).map { row in
            let minute: Int64 = row["minute"], week: Int64 = row["week"]
            return SpentMinute(at: Date(timeIntervalSince1970: TimeInterval(minute * 60)),
                               week: ResetTime(Date(timeIntervalSince1970: TimeInterval(week))), model: row["model"], dollars: row["usd"])
        }
    }

    private static func agentRuns(since start: Date, _ db: Database) throws -> [AgentRun] {
        guard try db.tableExists("agentRun") else { return [] }
        let sql = "SELECT * FROM agentRun WHERE endedAt >= ? ORDER BY endedAt, agent"
        return try Row.fetchAll(db, sql: sql, arguments: [start.timeIntervalSince1970]).map { row in
            AgentRun(agent: row["agent"], model: row["model"], effort: row["effort"],
                     startedAt: Date(timeIntervalSince1970: row["startedAt"]), endedAt: Date(timeIntervalSince1970: row["endedAt"]),
                     dollars: row["usd"])
        }
    }

    /// Account by account, so that each account's readings are found by its key and time.
    private static func readingLists(since start: Date, _ db: Database) throws -> [[Reading]] {
        try String.fetchAll(db, sql: "SELECT account FROM reading WHERE \(try isNotRemoved(db)) GROUP BY account ORDER BY MIN(id)").compactMap { account in
            let tenths = try tenths(of: account, since: start, db)
            let stored = try readings(db, where: "reading.account = ? AND reading.at >= ?", [account, start.timeIntervalSince1970]).map {
                Stored(id: $0.id, source: $0.source, sent: $0.sent.with(tenths[$0.id] ?? [:]))
            }
            return stored.isEmpty ? nil : folded(stored).map(\.reading)
        }
    }

    /// The percents in tenths that Claude's kept answers hold beside the whole ones, by reading and limit. A reading keeps
    /// the whole one, or 100 where the tenths have reached it. SQLite reads them out of the answers itself, because thirty
    /// days of answers are some 30 MB of JSON.
    ///
    /// The words are those of `limits[]`, as `providers/claude/parse.swift` reads them. An answer that says them otherwise,
    /// or not at all, has no tenths here. Of two rows of one limit the one more used stands, as in a reading.
    private static func tenths(of account: String, since start: Date, _ db: Database) throws -> [Int64: [Limit.Kind: Double]] {
        let rows = try Row.fetchAll(db, sql: """
            SELECT asking.reading AS reading, each.value ->> '$.kind' AS kind, each.value ->> '$.percent_precise' AS tenths,
                   CAST(each.value ->> '$.scope.model.display_name' AS TEXT) AS model
            FROM reading JOIN asking ON asking.reading = reading.id JOIN answer ON answer.hash = asking.answer,
                 json_each(iif(json_valid(CAST(answer.bytes AS TEXT)), CAST(answer.bytes AS TEXT), '{}'), '$.limits') AS each
            WHERE reading.account = ? AND reading.at >= ? AND each.type = 'object'
              AND json_type(each.value, '$.percent_precise') IN ('integer', 'real')
              AND each.value ->> '$.kind' IN ('session', 'weekly_all', 'weekly_scoped')
            """, arguments: [account, start.timeIntervalSince1970])
        var tenths: [Int64: [Limit.Kind: Double]] = [:]
        for row in rows {
            let kind: Limit.Kind
            switch row["kind"] as String {
            case "session": kind = Limit.Kind(model: nil, period: .session)
            case "weekly_all": kind = .week
            default:
                guard let model = Wire.text(row["model"] as String?) else { continue }
                kind = .modelWeek(model)
            }
            let (reading, used): (Int64, Double) = (row["reading"], row["tenths"])
            tenths[reading, default: [:]][kind] = max(used, tenths[reading]?[kind] ?? 0)
        }
        return tenths
    }
}

private nonisolated extension SentReading {
    /// The same reading with these percents in place of its own, each where it is within 1 of its own. The endpoint is
    /// undocumented, and a figure on another scale would pass for a percent. Near a limit the whole percent can stay at 99
    /// while the tenths reach 100.0.
    func with(_ used: [Kit.Limit.Kind: Double]) -> SentReading {
        SentReading(account: account, at: at, limits: limits.map { limit in
            let used = used[limit.kind].flatMap { abs($0 - limit.used) <= 1 ? $0 : nil } ?? limit.used
            return Limit(kind: limit.kind, used: used, resets: limit.resets, severity: limit.severity)
        }, plan: plan, extraUsage: extraUsage, credits: credits)
    }
}
