import Foundation
import Kit
@testable import Store
import Testing

/// The Recorder on its own: what an asking leaves, what the store says of its accounts, the watch
/// spans, and a reading given twice. Each expected value is worked by hand.
@Suite("The Recorder")
struct RecorderTests {
    let account = Kit.AccountID("00000000-0000-4000-8000-00000000000A")
    let t = Date(timeIntervalSince1970: 1_764_000_000)

    func reading(at: Date, week: Double) -> SentReading {
        SentReading(account: account, at: at, limits: [
            SentReading.Limit(kind: .week, used: week, resets: t + 3 * 86400 + 1, severity: .normal),
            SentReading.Limit(kind: .modelWeek("Fable"), used: 63, resets: nil),
        ], plan: nil, extraUsage: nil, credits: .init(count: 0, dollars: nil))
    }

    @Test("An asking that failed is kept as no reading, with its reason and the answer, and adds no reading")
    func aFailedAsking() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let refused = Asking(account: account, at: t, trigger: .manual, took: .milliseconds(850), outcome: .noReading(.rateLimited))
        try await recorder.record(refused, answer: Data(#"{"error":"rate_limited"}"#.utf8))

        #expect(try await recorder.askings(of: account) == [refused])
        #expect(try await recorder.readings().isEmpty)
        let census = try await recorder.census()
        #expect(census.readings.isEmpty)
        #expect((census.askings, census.answers) == (1, 1))
    }

    @Test("Each asking whose answer was kept comes back with the answer as it came, oldest first, and one with none does not")
    func answered() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let (shared, own) = (Data(#"{"limits":[]}"#.utf8), Data(#"{"limits":null}"#.utf8))
        let later = Asking(account: account, at: t + 60, trigger: .scheduled, took: .zero, outcome: .reading(reading(at: t + 60, week: 41)))
        let first = Asking(account: account, at: t, trigger: .manual, took: .zero, outcome: .noReading(.unreadableAnswer))
        let again = Asking(account: account, at: t + 120, trigger: .scheduled, took: .zero, outcome: .noReading(.unavailable))
        try await recorder.record(later, answer: shared)
        try await recorder.record(first, answer: own)
        try await recorder.record(again, answer: shared)
        try await recorder.record(Asking(account: account, at: t + 180, trigger: .wake, took: .zero, outcome: .noReading(.needsSignIn)), answer: nil)

        let kept = try await recorder.answered()
        #expect(kept.map(\.asking) == [first, later, again])
        #expect(kept.map(\.answer) == [own, shared, shared])
    }

    @Test("Askings that read keep each reading whole, each answer once, and say whether a limit moved")
    func askingsThatRead() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let answer = Data(#"{"seven_day":{"utilization":41}}"#.utf8)
        let polls = [(0.0, 41.0), (180, 41), (360, 42)].map { seconds, week in
            Asking(account: account, at: t + seconds, trigger: .scheduled, took: .milliseconds(300), outcome: .reading(reading(at: t + seconds, week: week)))
        }
        for poll in polls { try await recorder.record(poll, answer: answer) }

        let askings = try await recorder.askings(of: account)
        #expect(askings == polls)
        #expect(try await recorder.readings() == [polls.map { poll in
            guard case .reading(let sent) = poll.outcome else { fatalError() }
            return sent
        }])
        #expect(try await recorder.census().answers == 1)
        let moved = zip(askings.dropFirst(), askings).map { now, before -> Bool in
            guard case .reading(let a) = now.outcome, case .reading(let b) = before.outcome else { return false }
            return a.movesALimit(from: b)
        }
        #expect(moved == [false, true])
    }

    @Test("Each account's newest asking is the last at its latest time, whether it read or not")
    func newestAskings() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let other = Kit.AccountID("00000000-0000-4000-8000-00000000000B")
        let read = Asking(account: account, at: t, trigger: .scheduled, took: .zero, outcome: .reading(reading(at: t, week: 41)))
        let failed = Asking(account: account, at: t + 180, trigger: .scheduled, took: .zero, outcome: .noReading(.unavailable))
        let refused = Asking(account: other, at: t + 60, trigger: .manual, took: .zero, outcome: .noReading(.signInRefused))
        let again = Asking(account: other, at: t + 60, trigger: .manual, took: .zero, outcome: .noReading(.rateLimited))
        for asking in [failed, read, refused, again] { try await recorder.record(asking, answer: nil) }
        #expect(Set(try await recorder.newestAskings()) == [failed, again])

        let back = Asking(account: account, at: t + 360, trigger: .scheduled, took: .zero, outcome: .reading(reading(at: t + 360, week: 42)))
        try await recorder.record(back, answer: nil)
        #expect(Set(try await recorder.newestAskings()) == [back, again])
    }

    @Test("A reading given twice is kept once")
    func aReadingGivenTwice() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let sent = reading(at: t, week: 41)
        let first = try await recorder.db.write { try Recorder.ingest(sent, from: .poll, recordedAt: self.t, $0) }
        let census = try await recorder.census()
        let second = try await recorder.db.write { try Recorder.ingest(sent, from: .poll, recordedAt: self.t + 60, $0) }
        #expect(first.added && !second.added && first.id == second.id)
        #expect(try await recorder.census() == census)
        #expect(try await recorder.readings() == [[sent]])
    }

    @Test("A stored reading that holds Fable's week twice, at 30 and 95, reads back with the 95 alone, where the first was")
    func aKindStoredTwice() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        try await recorder.db.write { db in
            try db.execute(sql: """
                INSERT INTO reading (id, account, at, recordedAt, source, content) VALUES (1, ?, ?, ?, 'poll', 'twice');
                INSERT INTO readingLimit (reading, position, model, period, seconds, used, resets, severity)
                  VALUES (1, 0, 'Fable', 'week', NULL, 30, NULL, 'normal'), (1, 1, NULL, 'week', NULL, 40, NULL, NULL),
                         (1, 2, 'Fable', 'week', NULL, 95, NULL, 'critical');
                """, arguments: [account.rawValue, t.timeIntervalSince1970, t.timeIntervalSince1970])
        }
        #expect(try await recorder.readings() == [[SentReading(account: account, at: t, limits: [
            SentReading.Limit(kind: .modelWeek("Fable"), used: 95, resets: nil, severity: .critical),
            SentReading.Limit(kind: .week, used: 40, resets: nil),
        ])]])
        #expect(try await recorder.newestReadings().map(\.limits.count) == [2])
    }

    @Test("A store that never held an account says so, and one whose accounts were all removed says that")
    func neverHeldAndEmptied() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        #expect(try await recorder.accounts() == .neverHeld)
        let home = Account(id: account, provider: .openai, name: "Home", order: 0, status: .needsSignIn(failedRevision: nil), identity: nil)
        try await recorder.setAccounts([home])
        #expect(try await recorder.accounts() == .held([home]))
        try await recorder.setAccounts([])
        #expect(try await recorder.accounts() == .held([]))
    }

    @Test("A list with one id twice is refused whole, and the accounts stay as they were")
    func accountsWholeOrNotAtAll() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let work = Account(id: account, provider: .anthropic, name: "Work", order: 0, status: .connected, identity: nil)
        try await recorder.setAccounts([work])
        await #expect(throws: (any Error).self) { try await recorder.setAccounts([work, work]) }
        #expect(try await recorder.accounts() == .held([work]))
    }

    @Test("A beat inside the gap extends the span, and one after it opens a new span")
    func watchSpans() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        for seconds in [0.0, 60, 120, 100, 900, 960] { try await recorder.beat(at: t + seconds, gap: 180) }
        #expect(try await recorder.watchSpans() == [WatchSpan(from: t, to: t + 120), WatchSpan(from: t + 900, to: t + 960)])
    }

    @Test("A store opened to read only reads what the writer wrote, and writes nothing")
    func readingOnly() async throws {
        let folder = try LegacyFolder()
        let writer = try Recorder(file: folder.store)
        try await writer.setAccounts([])
        let reader = try Recorder(readingOnly: folder.store)
        #expect(try await reader.accounts() == .held([]))
        await #expect(throws: (any Error).self) { try await reader.setAccounts([]) }
    }

    @Test("A removed account takes its readings, its askings and its answers, and leaves an answer another account was sent too")
    func forgetAnAccount() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let other = Kit.AccountID("00000000-0000-4000-8000-00000000000B")
        let (shared, own) = (Data(#"{"seven_day":{}}"#.utf8), Data(#"{"email":"person@example.com"}"#.utf8))
        try await recorder.record(Asking(account: account, at: t, trigger: .scheduled, took: .zero, outcome: .reading(reading(at: t, week: 41))), answer: own)
        try await recorder.record(Asking(account: account, at: t + 60, trigger: .scheduled, took: .zero, outcome: .noReading(.unavailable)), answer: shared)
        let kept = Asking(account: other, at: t, trigger: .manual, took: .zero, outcome: .noReading(.rateLimited))
        try await recorder.record(kept, answer: shared)

        try await recorder.forget(account)
        #expect(try await recorder.askings(of: account).isEmpty)
        #expect(try await recorder.askings(of: other) == [kept])
        #expect(try await recorder.readings().isEmpty)
        let census = try await recorder.census()
        #expect((census.askings, census.answers) == (1, 1))
    }

    @Test("The recent readings are the week before the newest, from the newest reading before it that carries the week")
    func recentReadings() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let day: TimeInterval = 86400
        let session = SentReading(account: account, at: t - 7.5 * day, limits: [.init(kind: Limit.Kind(model: nil, period: .session), used: 9, resets: t)])
        let all = [reading(at: t - 9 * day, week: 10), reading(at: t - 8 * day, week: 20), session, reading(at: t - 3 * day, week: 30), reading(at: t, week: 40)]
        for sent in all {
            try await recorder.record(Asking(account: account, at: sent.at, trigger: .scheduled, took: .zero, outcome: .reading(sent)), answer: nil)
        }
        // The week before the newest starts seven days back; the newest reading before that carrying the
        // week is eight days back, and the session alone half a day after it comes with it.
        #expect(try await recorder.recentReadings(of: account) == Array(all.dropFirst()))
        #expect(try await recorder.recentReadings() == [Array(all.dropFirst())])
        #expect(try await recorder.newestReadings() == [all.last!])
        #expect(try await recorder.recentReadings(of: Kit.AccountID("00000000-0000-4000-8000-00000000000B")).isEmpty)
    }
}

@Suite("The store's files")
struct StoreFileTests {
    @Test("A new store and its side files are their owner's alone to read")
    func ownerOnly() async throws {
        let folder = try LegacyFolder()
        let recorder = try Recorder(file: folder.store)
        try await recorder.beat(at: Date(timeIntervalSince1970: 1_764_000_000), gap: 150)
        var seen = 0
        for suffix in ["", "-wal", "-shm"] where FileManager.default.fileExists(atPath: folder.store.path + suffix) {
            let mode = try #require(try FileManager.default.attributesOfItem(atPath: folder.store.path + suffix)[.posixPermissions] as? NSNumber)
            #expect(mode.intValue & 0o777 == 0o600, "history.sqlite\(suffix)")
            seen += 1
        }
        // The store itself and, after a write, its write-ahead log.
        #expect(seen >= 2)
    }
}
