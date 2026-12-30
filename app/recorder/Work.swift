import Foundation
internal import GRDB
import Kit

nonisolated extension Recorder {
    /// The record of work since a moment: the minutes of `spend` that start then or later, the runs of `agentRun` that
    /// ended then or later, and each account's readings from then on, one for each moment as `recentReadings()` folds
    /// them. An account with no reading in that time has no list, and nor has one whose removal is noted. A store that an earlier version wrote, opened to read
    /// only, has no record of work, so its spend and its runs are empty.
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
            let stored = try readings(db, where: "reading.account = ? AND reading.at >= ?", [account, start.timeIntervalSince1970])
            return stored.isEmpty ? nil : folded(stored).map(\.reading)
        }
    }
}
