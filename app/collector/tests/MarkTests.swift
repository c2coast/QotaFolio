import Foundation
import Kit
import QotaFolioCore
import Testing

/// A session's report of work through the store: the real loops, the real record and scripted servers, on a clock
/// the test moves. Each server answers in two seconds of that clock. Every time here is worked by hand from the
/// rule: a marked account is asked once its newest reading is 180 seconds old, and the store keeps that asking as
/// `scheduled`, the word every earlier build reads.
@Suite("A report of work")
@MainActor
struct MarkTests {
    static let stranger = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000C1")!)

    /// The start asks at the moment and reads 2 s later. The mark at 62 s, when the reading is 60 s old, finds the
    /// loop asleep until the pace's half hour, wakes it, and sets it for 182 s.
    @Test(.timeLimit(.minutes(1)))
    func `a mark wakes a sleeping loop, and the asking it makes is kept as scheduled`() async throws {
        let servers = Servers([.anthropicUsage: [.init(200, Answers.claude)]])
        let desk = try await Polls.desk(servers, accounts: [Polls.claude])
        desk.store.start()
        await desk.settled()
        servers.clock.advance(by: .seconds(60))
        desk.store.reportWork(on: [Polls.claude])
        servers.clock.advance(by: .seconds(119))
        await desk.settled()
        #expect(servers.sent.count == 1)

        servers.clock.advance(by: .seconds(1))
        try await Self.until { desk.store.askings[Polls.claude]?.at == Polls.moment + 182 }
        let kept = try await desk.answered()
        #expect(kept.map(\.asking.trigger) == [.accountAdded, .scheduled])
        #expect(kept.map(\.asking.at) == [Polls.moment, Polls.moment + 182])
        #expect(kept.last?.asking.took == .seconds(2))
    }

    /// The start's asking ends at 2 s, and the lease with it. The mark at 62 s finds nothing in the air and the
    /// asking 120 s away, and takes a user-initiated lease, so that App Nap does not stretch the wait. The asking at
    /// 182 s spends the mark and ends at 184 s with no new one, and the lease ends with it.
    @Test(.timeLimit(.minutes(1)))
    func `a mark holds a user-initiated lease until the asking it waits for ends`() async throws {
        let servers = Servers([.anthropicUsage: [.init(200, Answers.claude)]])
        let lease = KeptLease()
        let desk = try await Polls.desk(servers, accounts: [Polls.claude], lease: lease)
        desk.store.start()
        await desk.settled()
        #expect(lease.calls.last == .end)

        servers.clock.advance(by: .seconds(60))
        desk.store.reportWork(on: [Polls.claude])
        #expect(lease.calls.last == .begin(userInitiated: true))

        servers.clock.advance(by: .seconds(120))
        try await Self.until { servers.sent.count == 2 && desk.store.loops[Polls.claude]?.asking == nil }
        #expect(lease.calls.last == .end)
        #expect(try await desk.answered().map(\.asking.at) == [Polls.moment, Polls.moment + 182])
    }

    /// At 402 s the reading of 2 s is 400 s old, so a mark on the known account would ask at once.
    @Test(.timeLimit(.minutes(1)))
    func `a mark on an account the store does not know does nothing`() async throws {
        let servers = Servers([.anthropicUsage: [.init(200, Answers.claude)]])
        let desk = try await Polls.desk(servers, accounts: [Polls.claude])
        desk.store.start()
        await desk.settled()
        servers.clock.advance(by: .seconds(400))
        desk.store.reportWork(on: [Self.stranger])
        await desk.settled()
        servers.clock.advance(by: .seconds(600))
        await desk.settled()
        #expect(servers.sent.count == 1)
        #expect(try await desk.answered().map(\.asking.at) == [Polls.moment])
    }

    /// The displays are dark from the start, so the start asks nobody. The mark asks Claude at once, as it has no
    /// reading; ChatGPT, unmarked, is not asked in the two hours after.
    @Test(.timeLimit(.minutes(1)))
    func `with the displays dark, a marked account is asked and an unmarked one is not`() async throws {
        let servers = Servers([.anthropicUsage: [.init(200, Answers.claude)], .openAIUsage: [.init(200, Answers.codex)]])
        let desk = try await Polls.desk(servers, dark: true)
        desk.store.start()
        await desk.settled()
        #expect(servers.sent.isEmpty)

        desk.store.reportWork(on: [Polls.claude])
        await desk.settled()
        servers.clock.advance(by: .seconds(7_200))
        await desk.settled()
        #expect(servers.sent(to: .anthropicUsage).count == 1)
        #expect(servers.sent(to: .openAIUsage).isEmpty)
        let kept = try await desk.answered()
        #expect(kept.map(\.asking.trigger) == [.scheduled])
        #expect(kept.map(\.asking.at) == [Polls.moment])
    }

    /// The Mac sleeps at 402 s, when the reading of 2 s is 400 s old, and a mark then asks nothing. It wakes at
    /// 1,402 s and gives its network three seconds: at 1,405 s the wake asks, and spends the mark.
    @Test(.timeLimit(.minutes(1)))
    func `a mark while the Mac sleeps is asked three seconds after it wakes, and not before`() async throws {
        let servers = Servers([.anthropicUsage: [.init(200, Answers.claude)]])
        let desk = try await Polls.desk(servers, accounts: [Polls.claude])
        desk.store.start()
        await desk.settled()
        servers.clock.advance(by: .seconds(400))
        desk.store.handleSleep()
        desk.store.reportWork(on: [Polls.claude])
        servers.clock.advance(by: .seconds(1_000))
        desk.store.handleWake()
        servers.clock.advance(by: .seconds(2))
        await desk.settled()
        #expect(servers.sent.count == 1)

        servers.clock.advance(by: .seconds(1))
        try await Self.until { desk.store.askings[Polls.claude]?.at == Polls.moment + 1_405 }
        let kept = try await desk.answered()
        #expect(kept.map(\.asking.trigger) == [.accountAdded, .wake])
    }

    /// The start asks both accounts, two seconds each. At 204 s the floor is past for both, and the footer's Refresh
    /// asks them again: it spins until both askings end, shows its tick, and clears five seconds later.
    @Test(.timeLimit(.minutes(1)))
    func `a Refresh spins until every account's asking ends, then ticks, and clears five seconds later`() async throws {
        let servers = Servers([.anthropicUsage: [.init(200, Answers.claude)], .openAIUsage: [.init(200, Answers.codex)]])
        let desk = try await Polls.desk(servers)
        desk.store.start()
        await desk.settled()
        servers.clock.advance(by: .seconds(200))
        desk.store.requestRefreshAll()
        #expect(desk.store.manualRefresh == .inProgress(id: 1, total: 2))
        await desk.settled()
        guard case .completed(id: 1, _) = desk.store.manualRefresh else {
            Issue.record("the Refresh did not tick once both askings ended: \(String(describing: desk.store.manualRefresh))")
            return
        }
        servers.clock.advance(by: .seconds(5))
        try await Self.until { desk.store.manualRefresh == nil }
        let kept = try await desk.answered()
        #expect(kept.map(\.asking.trigger) == [.accountAdded, .accountAdded, .manual, .manual])
    }

    /// The server takes the start's request and never answers. Five minutes in, the asking meets its ceiling and
    /// ends as an answer that did not come, and the loop goes on.
    @Test(.timeLimit(.minutes(1)))
    func `a request that never answers ends at its ceiling, five minutes in`() async throws {
        let servers = Servers([.anthropicUsage: [.hold]])
        let desk = try await Polls.desk(servers, accounts: [Polls.claude])
        desk.store.start()
        servers.clock.advance(by: .seconds(299))
        #expect(desk.store.loops[Polls.claude]?.asking != nil)

        servers.clock.advance(by: .seconds(1))
        try await Self.until { desk.store.askings[Polls.claude] != nil }
        #expect(desk.phase(Polls.claude) == .stale(.temporarilyUnavailable))
        #expect(desk.store.loops[Polls.claude]?.asking == nil)
        #expect(desk.store.askings[Polls.claude] == Asking(account: AskingTests.claude, at: Polls.moment, trigger: .accountAdded,
                                                           took: .seconds(300), outcome: .noReading(.unavailable)))
        #expect(try await desk.answered().isEmpty)
    }

    /// Returns once `done` holds, looking again every few milliseconds; the test's time limit bounds it.
    static func until(_ done: () -> Bool) async throws {
        while !done() {
            try await Task.sleep(for: .milliseconds(2))
        }
    }
}

/// An activity lease that keeps every call made to it, in order, and takes nothing of the Mac.
@MainActor
final class KeptLease: ProcessActivityLeasing {
    enum Call: Equatable {
        case begin(userInitiated: Bool)
        case end
    }

    private(set) var calls: [Call] = []

    func begin(reason: StaticString, isUserInitiated: Bool) { calls.append(.begin(userInitiated: isUserInitiated)) }
    func end() { calls.append(.end) }
}
