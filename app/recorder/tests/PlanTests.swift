import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// What a launch, a poll, `qota status` and the record of work cost: the readings they need, and never the whole
/// store. Each statement they run is put to SQLite's query planner, which must find a reading's limits
/// through the reading's key, never by reading a table of limits whole. The planner has no statistics
/// of a store the app writes, so it chooses for this small store the plan it chooses for a year's.
@Suite("What the store's readers read")
struct PlanTests {
    let account = Kit.AccountID("00000000-0000-4000-8000-00000000000A")
    let t = Date(timeIntervalSince1970: 1_764_000_000)

    @Test("A launch, a poll, qota status and the record of work find each reading's limits by its key, and read no table of limits whole")
    func noLimitTableWhole() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        // A reading eight days before the newest, so the week and the reading before it both count.
        for at in [t - 8 * 86400, t] {
            let sent = SentReading(account: account, at: at, limits: [
                SentReading.Limit(kind: .week, used: 41, resets: at + 86400),
                SentReading.Limit(kind: Limit.Kind(label: "Spark", period: .week), used: 12, resets: nil),
            ])
            try await recorder.record(Asking(account: account, at: at, trigger: .scheduled, took: .zero, outcome: .reading(sent)), answer: nil)
        }

        let (run, counts) = try await recorder.db.read { db in
            var run: [String] = []
            db.trace { event in
                if case .statement(let statement) = event { run.append(statement.expandedSQL) }
            }
            defer { db.trace(options: [], nil) }
            let counts = [try Recorder.newestReadings(db).count, try Recorder.recentReadings(of: account, db).count,
                          try Recorder.newestAskings(db).count, try Recorder.work(since: t - 30 * 86400, db).readings.joined().count]
            return (run, counts)
        }
        #expect(counts == [1, 2, 1, 2])

        let reads = run.filter { $0.uppercased().hasPrefix("SELECT") }
        #expect(reads.contains { $0.contains("labelledLimit") })
        let plans = try await recorder.db.read { db in
            try reads.map { sql in (sql, try Row.fetchAll(db, sql: "EXPLAIN QUERY PLAN \(sql)").map { $0["detail"] as String }) }
        }
        for (sql, plan) in plans {
            let whole = plan.filter { $0.hasPrefix("SCAN readingLimit") || $0.hasPrefix("SCAN labelledLimit") }
            #expect(whole.isEmpty, "\(sql)\n\(plan.joined(separator: "\n"))")
        }
    }
}
