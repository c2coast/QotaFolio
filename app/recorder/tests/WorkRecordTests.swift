import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The record of work read back, from rows written through the Recorder's own `add` and `record`: each part's edge
/// and order, two accounts, and a store from before the record. Each expected value is worked by hand.
@Suite("The record of work read back")
struct WorkRecordTests {
    let alpha = AccountID("00000000-0000-4000-8000-00000000000A")
    let beta = AccountID("00000000-0000-4000-8000-00000000000B")
    let gone = AccountID("00000000-0000-4000-8000-00000000000C")
    /// 29,400,000 whole minutes since 1970.
    let t = Date(timeIntervalSince1970: 1_764_000_000)
    /// On a whole minute, as `ResetTime` keeps it.
    let week = ResetTime(Date(timeIntervalSince1970: 1_764_499_980))
    let other = ResetTime(Date(timeIntervalSince1970: 1_764_600_000))
    let opus = "claude-opus-5-5", sonnet = "claude-sonnet-5-5"

    func fresh() throws -> Recorder { try Recorder(file: try LegacyFolder().store) }

    func record(_ recorder: Recorder, _ account: AccountID, at: Date, used: Double) async throws {
        let sent = SentReading(account: account, at: at, limits: [SentReading.Limit(kind: .week, used: used, resets: t + 86401)])
        try await recorder.record(Asking(account: account, at: at, trigger: .scheduled, took: .zero, outcome: .reading(sent)), answer: nil)
    }

    /// The reading as the Engine reads it: the percent in hundredths, and the reset, sent a second past, on its minute.
    func reading(_ account: AccountID, at: Date, hundredths: Int) -> Reading {
        Reading(account: account, at: at, limits: [
            Limit(kind: .week, used: Percent(basisPoints: hundredths)!, resets: ResetTime(Date(timeIntervalSince1970: 1_764_086_400))),
        ])
    }

    @Test("Spend is each minute that starts at or after the moment, oldest first")
    func spend() async throws {
        let recorder = try fresh()
        let posts = [
            Spent(at: t + 125, week: week, dollars: [sonnet: 0.25], finished: []),
            Spent(at: t + 65, week: week, dollars: [sonnet: 0.5, opus: 1], finished: []),
            Spent(at: t + 70, week: other, dollars: [opus: -0.25], finished: []),
            Spent(at: t + 59, week: week, dollars: [opus: 4], finished: []),
            Spent(at: t - 1, week: week, dollars: [opus: 8], finished: []),
        ]
        for spent in posts { try await recorder.add(spent) }

        let fromTheMinute = [
            SpentMinute(at: t, week: week, model: opus, dollars: 4),
            SpentMinute(at: t + 60, week: week, model: opus, dollars: 1),
            SpentMinute(at: t + 60, week: week, model: sonnet, dollars: 0.5),
            SpentMinute(at: t + 60, week: other, model: opus, dollars: -0.25),
            SpentMinute(at: t + 120, week: week, model: sonnet, dollars: 0.25),
        ]
        // A moment on a minute's start takes that minute, and one a second later leaves it.
        #expect(try await recorder.work(since: t).spend == fromTheMinute)
        #expect(try await recorder.work(since: t + 1).spend == Array(fromTheMinute.dropFirst()))
    }

    @Test("Runs are those that ended at or after the moment, by their end, oldest first")
    func runs() async throws {
        let recorder = try fresh()
        func run(_ agent: String, start: TimeInterval, end: TimeInterval, effort: String? = "high") -> AgentRun {
            AgentRun(agent: agent, model: opus, effort: effort, startedAt: t + start, endedAt: t + end, dollars: 2)
        }
        let late = run("a1", start: 10, end: 900), early = run("a2", start: -600, end: 0, effort: nil)
        let before = run("a3", start: -600, end: -1), middle = run("a4", start: -900, end: 300)
        try await recorder.add(Spent(at: t + 900, week: week, dollars: [:], finished: [late, before]))
        try await recorder.add(Spent(at: t, week: week, dollars: [:], finished: [middle, early]))

        #expect(try await recorder.work(since: t).runs == [early, middle, late])
    }

    @Test("Each account's readings from the moment on, oldest first, the accounts as the store first heard of them, one with none left out")
    func readings() async throws {
        let recorder = try fresh()
        try await record(recorder, gone, at: t - 3600, used: 90)
        try await record(recorder, beta, at: t - 180, used: 10)
        try await record(recorder, beta, at: t + 360, used: 12)
        try await record(recorder, alpha, at: t, used: 41.5)
        try await record(recorder, beta, at: t + 180, used: 11)
        try await record(recorder, alpha, at: t - 1, used: 40)

        #expect(try await recorder.work(since: t).readings == [
            [reading(beta, at: t + 180, hundredths: 1100), reading(beta, at: t + 360, hundredths: 1200)],
            [reading(alpha, at: t, hundredths: 4150)],
        ])
    }

    /// Claude's answer as it is sent, short of what nothing reads: each amount whole, 34, 45 and 34, and in tenths beside it.
    /// The third is odd: 0.338 is 34 percent on a scale of one, beside entries that are no rows.
    @Test("A reading whose kept answer holds tenths comes back in tenths and with its credits, one without or on another scale as it was, and no other reader sees them")
    func tenths() async throws {
        let recorder = try fresh()
        let session = Limit.Kind(model: nil, period: .session)
        func record(at: Date, week: Double = 34, answer: String) async throws {
            let sent = SentReading(account: alpha, at: at, limits: [(session, 34.0), (.week, week), (.modelWeek("Fable"), 45)].map {
                SentReading.Limit(kind: $0.0, used: $0.1, resets: nil)
            }, extraUsage: .init(isEnabled: true, monthlyLimit: nil, usedCredits: 12.5, utilization: nil, currency: nil))
            try await recorder.record(Asking(account: alpha, at: at, trigger: .scheduled, took: .zero, outcome: .reading(sent)), answer: Data(answer.utf8))
        }
        try await record(at: t, answer: #"{"five_hour": null, "limits": [{"kind": "session", "percent": 34, "scope": null, "percent_precise": 33.6}, "#
            + #"{"kind": "weekly_all", "percent": 34, "scope": null, "percent_precise": 33.8}, "#
            + #"{"kind": "weekly_scoped", "percent": 45, "scope": {"model": {"id": null, "display_name": "Fable"}}, "percent_precise": 44.8}]}"#)
        try await record(at: t + 180, answer: #"{"limits": [{"kind": "session", "percent": 34}, {"kind": "weekly_all", "percent": 34, "percent_precise": null}]}"#)
        try await record(at: t + 360, answer: #"{"limits": [7, "word", null, {"kind": "weekly_all", "percent": 34, "percent_precise": 0.338}]}"#)
        // Exactly 1 apart, as near a limit.
        try await record(at: t + 540, week: 99, answer: #"{"limits": [{"kind": "weekly_all", "percent": 99, "percent_precise": 100.0}]}"#)

        func used(_ readings: [Reading]) -> [[Double]] { readings.map { $0.limits.map(\.used.value) } }
        let readings = try await recorder.work(since: t).readings[0]
        #expect(used(readings) == [[33.6, 33.8, 44.8], [34, 34, 45], [34, 34, 45], [34, 100, 45]])
        #expect(readings.map(\.creditsUsed) == [12.5, 12.5, 12.5, 12.5])
        #expect(used(try await recorder.recentReadings(of: alpha).map(\.reading)) == [[34, 34, 45], [34, 34, 45], [34, 34, 45], [34, 99, 45]])
    }

    @Test("Two sources of one moment are one reading, the poll's")
    func oneForEachMoment() async throws {
        let recorder = try fresh()
        let trace = SentReading(account: alpha, at: t, limits: [SentReading.Limit(kind: .week, used: 40, resets: t + 86401)])
        _ = try await recorder.db.write { try Recorder.ingest(trace, from: .legacyHistory, recordedAt: self.t, $0) }
        try await record(recorder, alpha, at: t, used: 41)

        #expect(try await recorder.work(since: t).readings == [[reading(alpha, at: t, hundredths: 4100)]])
    }

    @Test("A store from before the record of work, opened to read only, has its readings and no spend and no runs",
          arguments: ["1", "3"])
    func anEarlierStore(upTo migration: String) async throws {
        let file = try LegacyFolder().store
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool, upTo: migration)
        let sent = SentReading(account: alpha, at: t, limits: [SentReading.Limit(kind: .week, used: 41, resets: t + 86401)])
        _ = try await pool.write { try Recorder.ingest(sent, from: .poll, recordedAt: self.t, $0) }
        try pool.close()

        let reader = try Recorder(readingOnly: file)
        #expect(try await reader.work(since: t) == WorkRecord(spend: [], runs: [], readings: [[reading(alpha, at: t, hundredths: 4100)]]))
        try reader.close()
    }
}
