import Foundation
internal import GRDB
import Kit

/// The table `estimate`: a row for each estimate that a Claude was given, with a number that is never given twice, which Kit's `EstimateRow` describes.
/// Kit writes `said` and `took` as JSON and reads them.
///
/// A row is open while it has its loop, and what its work took is written to it again and again. Settled it has none, and no write reaches it any more. A row that this
/// build cannot read was written by a later one: it is passed over and left as it is, its loop too, because without it the later build would take the row for a
/// settled one and leave its types in.
///
/// Two requests can work out one row at once. So what a row took is written only where the word that its work is over still stands as it was when that was worked
/// out, and an older one that lands over a newer one is put right by the next request.
nonisolated extension Recorder {
    /// What one request changes. All of it is written or none.
    struct EstimateWrite {
        /// The word that the work of an estimate is over, or nil to take it back, with the number of the estimate.
        var word: (number: Int, overAt: Date?)?
        /// Open rows as they were worked out, some of them settled by that.
        var rows: [EstimateRow] = []
        /// The estimates to keep, each with the loop that asked.
        var new: [(loop: String, said: KeptEstimate)] = []
    }

    /// The estimates with their loop, oldest first.
    static func openEstimates(_ db: Database) throws -> [EstimateRow] {
        guard try db.tableExists("estimate") else { return [] }
        return try Row.fetchAll(db, sql: "SELECT * FROM estimate WHERE loop IS NOT NULL ORDER BY number").compactMap(estimate)
    }

    /// The latest that the next ones learn from, up to so many. They are looked for from the newest back, so the table is not read whole.
    static func taughtEstimates(_ most: Int, _ db: Database) throws -> [EstimateRow] {
        guard try db.tableExists("estimate") else { return [] }
        var taught: [EstimateRow] = []
        let rows = try Row.fetchCursor(db, sql: "SELECT * FROM estimate WHERE overAt IS NOT NULL AND took IS NOT NULL ORDER BY number DESC")
        while taught.count < most, let row = try rows.next() {
            if let one = estimate(row), one.took?.held != nil { taught.append(one) }
        }
        return taught
    }

    /// The estimate of a number: nil when none is kept, and else as this build reads it, which is nil again for a row of a later one.
    static func estimate(_ number: Int, _ db: Database) throws -> EstimateRow?? {
        guard try db.tableExists("estimate") else { return .none }
        return try Row.fetchOne(db, sql: "SELECT * FROM estimate WHERE number = ?", arguments: [number]).map(estimate)
    }

    private static func estimate(_ row: Row) -> EstimateRow? {
        func date(_ name: String) -> Date? { (row[name] as Double?).map(Date.init(timeIntervalSince1970:)) }
        return EstimateRow(number: row["number"], at: date("at")!, loop: row["loop"], said: row["said"], overAt: date("overAt"), took: row["took"])
    }

    /// Writes what a request changed, and returns the numbers of the new ones in their order. The first word stands.
    func write(_ write: EstimateWrite) async throws -> [Int] {
        try await db.write { db in
            if let word = write.word {
                try db.execute(sql: "UPDATE estimate SET overAt = \(word.overAt == nil ? "?" : "coalesce(overAt, ?)") WHERE number = ? AND loop IS NOT NULL",
                               arguments: [word.overAt?.timeIntervalSince1970, word.number])
            }
            for row in write.rows { try Self.write(row, db) }
            return try write.new.map { loop, said in
                try db.execute(sql: "INSERT INTO estimate (at, loop, said) VALUES (?, ?, ?)", arguments: [said.at.timeIntervalSince1970, loop, said.json])
                return Int(db.lastInsertedRowID)
            }
        }
    }

    private static func write(_ row: EstimateRow, _ db: Database) throws {
        try db.execute(sql: "UPDATE estimate SET loop = ?, said = ?, took = ? WHERE number = ? AND loop IS NOT NULL AND overAt IS ?",
                       arguments: [row.loop, row.saidJSON, row.tookJSON, row.number, row.overAt?.timeIntervalSince1970])
    }

    /// Inside the write that keeps a post's runs, and deletes those of thirty days before: each estimate that was made longer ago is settled with what it took when
    /// that was last worked out, and deleted when it has none. So nobody has to ask for an estimate for the last ones to go.
    static func settleEstimates(at now: Date, _ db: Database) throws {
        let old = try Row.fetchAll(db, sql: "SELECT * FROM estimate WHERE at < ? AND (loop IS NOT NULL OR took IS NULL)", arguments: [now.timeIntervalSince1970 - EstimateRow.kept])
        for row in old.compactMap(estimate) {
            if row.took == nil {
                try db.execute(sql: "DELETE FROM estimate WHERE number = ?", arguments: [row.number])
            } else {
                try write(row.settled(), db)
            }
        }
    }
}
