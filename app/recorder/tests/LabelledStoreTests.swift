import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The store's second migration: a labelled limit goes in and comes back the same, a reading the
/// store held before it is not added twice, and version 1.4.0 still opens the store and never sees a
/// labelled limit. Each expected value is worked by hand.
@Suite("The store and the provider's own label")
struct LabelledStoreTests {
    let account = Kit.AccountID("00000000-0000-4000-8000-00000000000A")
    let t = Date(timeIntervalSince1970: 1_764_000_000)

    /// The reading 1.4.0 wrote: the week and Fable's week, and the plan.
    var known: SentReading {
        SentReading(account: account, at: t, limits: [
            SentReading.Limit(kind: .week, used: 41, resets: t + 3 * 86400 + 1, severity: .normal),
            SentReading.Limit(kind: .modelWeek("Fable"), used: 63, resets: nil),
        ], plan: "Max 20x")
    }

    /// 1.4.0's hash of `known`, worked from the text it hashes:
    /// `7:Max 20x,_,4:week,1:-,16:4044800000000000,16:41da4a1d60400000,6:normal,5:Fable,4:week,1:-,16:404f800000000000,1:-,_`.
    static let knownHash = "5b600eb4272dddbe389fe2777dd86cfb4a8d2a2711018d4f784abee785c8e9e4"

    /// A store as 1.4.0 left it: the first migration alone, holding `known`.
    func storeOf140() async throws -> URL {
        let file = try LegacyFolder().store
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool, upTo: "1")
        try await pool.write { db in
            try db.execute(sql: """
                INSERT INTO reading (id, account, at, recordedAt, source, content, plan) VALUES (1, ?, ?, ?, 'poll', ?, 'Max 20x');
                INSERT INTO readingLimit (reading, position, model, period, seconds, used, resets, severity)
                  VALUES (1, 0, NULL, 'week', NULL, 41, ?, 'normal'), (1, 1, 'Fable', 'week', NULL, 63, NULL, NULL);
                """, arguments: [account.rawValue, t.timeIntervalSince1970, t.timeIntervalSince1970, Self.knownHash,
                                 (t + 3 * 86400 + 1).timeIntervalSince1970])
        }
        try pool.close()
        return file
    }

    @Test("A store of 1.4.0 opened to read only reads as it stands, and is not migrated")
    func readingAStoreOf140() async throws {
        let file = try await storeOf140()
        let reader = try Recorder(readingOnly: file)
        #expect(try await reader.readings() == [[known]])
        #expect(try await reader.census().readings.compactMap(\.limit) == [.week, .modelWeek("Fable")])
        try reader.close()
        let pool = try DatabasePool(path: file.path)
        #expect(try await pool.read { try Recorder.schema.appliedMigrations($0) } == ["1"])
        try pool.close()
    }

    @Test("A store at the first migration, holding a reading, is migrated, and the same reading again adds nothing")
    func aStoreOf140() async throws {
        let file = try await storeOf140()
        let recorder = try Recorder(file: file)
        #expect(try await recorder.readings() == [[known]])
        let census = try await recorder.census()
        let again = try await recorder.db.write { try Recorder.ingest(self.known, from: .poll, recordedAt: self.t + 60, $0) }
        #expect(again.id == 1 && !again.added)
        #expect(try await recorder.census() == census)
    }

    /// Every scope beside one another: the week, a model's week, one label over two periods, a label
    /// that is a model's name, and a label over a length of its own with a severity.
    var labelled: SentReading {
        SentReading(account: account, at: t + 300, limits: [
            SentReading.Limit(kind: .week, used: 41.5, resets: t + 3 * 86400 + 1, severity: .normal),
            SentReading.Limit(kind: Limit.Kind(label: "Spark", period: .week), used: 12.25, resets: t + 86400),
            SentReading.Limit(kind: .modelWeek("Fable"), used: 63, resets: nil),
            SentReading.Limit(kind: Limit.Kind(label: "Spark", period: .session), used: 80, resets: t + 3600, severity: .warning),
            SentReading.Limit(kind: Limit.Kind(label: "Fable", period: .week), used: 7, resets: nil),
            SentReading.Limit(kind: Limit.Kind(label: "Monthly design", period: .other(seconds: 30 * 86400)), used: 99.9, resets: nil, severity: .critical),
        ])
    }

    @Test("A labelled limit goes into the store and comes back the same, in the order sent")
    func roundTrip() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let first = try await recorder.db.write { try Recorder.ingest(self.labelled, from: .poll, recordedAt: self.t, $0) }
        #expect(first.added)
        #expect(try await recorder.readings() == [[labelled]])
        #expect(try await recorder.newestReadings() == [labelled])
        #expect(try await recorder.recentReadings(of: account) == [labelled])
        let again = try await recorder.db.write { try Recorder.ingest(self.labelled, from: .poll, recordedAt: self.t, $0) }
        #expect(again.id == first.id && !again.added)

        // The same numbers with the label as a model are another reading.
        let asModel = SentReading(account: account, at: t + 300, limits: labelled.limits.map {
            guard case .labelled(let label) = $0.kind.scope else { return $0 }
            return SentReading.Limit(kind: Limit.Kind(model: label, period: $0.kind.period), used: $0.used, resets: $0.resets, severity: $0.severity)
        })
        #expect(Recorder.hash(asModel) != Recorder.hash(labelled))

        let kinds = try await recorder.census().readings.compactMap(\.limit)
        #expect(Set(kinds) == Set(labelled.limits.map(\.kind)))
    }

    @Test("Version 1.4.0 opens a store with the second migration, and reads only the limits it knows")
    func goingBack() async throws {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        _ = try await recorder.db.write { try Recorder.ingest(self.labelled, from: .poll, recordedAt: self.t, $0) }
        try recorder.close()

        // 1.4.0's migrator registers the first migration alone.
        let old = {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("1") { _ in Issue.record("1.4.0 ran the first migration again") }
            return migrator
        }()
        let pool = try DatabasePool(path: file.path)
        try old.migrate(pool)
        try await pool.read { db in
            #expect(try old.hasCompletedMigrations(db))
            let rows = try Row.fetchAll(db, sql: "SELECT model, period FROM readingLimit ORDER BY position")
            #expect(rows.map { [$0["model"], $0["period"]] as [String?] } == [[nil, "week"], ["Fable", "week"]])
        }
        try pool.close()
    }
}
