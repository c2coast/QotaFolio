import Foundation
@testable import Kit
import Testing

/// What a person's record hands to the drawing board, on turns and accounts written by hand.
@Suite("The record as the drawing board reads it")
struct BoardRecordTests {
    /// An agent in two turns: its launch, and what the notice of its own agent opened.
    static func agent(_ change: (inout [Run]) -> Void = { _ in }) -> [Run] {
        var turns = [
            HandTurn.run("t1", "a1", .subagent, opened: .launch, type: "Explore", from: 0, to: 60, outcome: .answer, requests: 7, context: (30_000, 50_000),
                         tokens: [10, 40_000, 1_000, 200_000, 3_000], steps: 12, firstRead: 7_500, lastOutput: 500, briefChars: 2_000),
            HandTurn.run("t2", "a1", .subagent, opened: .report, type: "Explore", from: 90, to: 120, outcome: .answer, requests: 2, context: (51_000, 60_000),
                         tokens: [4, 9_000, 0, 110_000, 1_000], steps: 3, firstRead: 50_000, lastOutput: 800),
        ]
        change(&turns)
        return turns
    }

    static func record(_ runs: [Run] = [], _ world: FitWorld = FitWorld(), week: SessionWeek? = nil) -> BoardRecord {
        BoardRecord(runs: runs, work: WorkRecord(spend: world.spend.sorted { $0.at < $1.at }, runs: world.runs, readings: world.readings.map { $0.map(\.reading) }),
                    accounts: world.accounts, hidden: world.hidden, readings: world.readings, sessionWeek: week, now: world.now)
    }

    /// 7,500 of the 30,000 that it started on were shared: a quarter.
    @Test func `an agent is its turns from the launch to the answer, added up`() throws {
        let agent = try #require(Self.record(Self.agent()).agents.first)
        #expect(agent.model == "opus-5-6" && agent.effort == "high" && agent.type == "Explore")
        #expect(agent.ended == RoomSpentTests.date(120).timeIntervalSince1970)
        #expect(agent.requests == 9 && agent.steps == 15 && agent.start == 30_000 && agent.last == 60_000 && agent.brief == 2_000)
        #expect(agent.written5m == 49_000 && agent.written1h == 1_000 && agent.output == 4_000 && agent.lastOutput == 800)
        #expect(agent.cached == 0.25)
    }

    /// A change to an agent after which it teaches nothing, and why.
    struct Silent: Sendable, CustomTestStringConvertible {
        let why: String
        let change: @Sendable (inout [Run]) -> Void
        var testDescription: String { why }

        init(why: String, _ change: @escaping @Sendable (inout [Run]) -> Void) { (self.why, self.change) = (why, change) }
    }

    @Test(arguments: [
        Silent(why: "an older plugin said one of its turns") { $0[1].steps = nil },
        Silent(why: "an older plugin said its start") { $0[0].firstRead = nil },
        Silent(why: "it runs still") { $0[1].outcome = nil },
        Silent(why: "it was stopped") { $0[1].outcome = .aborted },
        Silent(why: "a part of it was not heard") { $0[0].whole = false },
        Silent(why: "its model changed on the way") { $0[1].model = "claude-sonnet-5-6" },
        Silent(why: "it was compacted") { $0[1].last = 20_000 },
        Silent(why: "its launch is not on record") { $0.removeFirst() },
        Silent(why: "it is a pane") { for i in $0.indices { $0[i].kind = .pane } },
    ])
    func `an agent teaches no rate when`(silent: Silent) {
        #expect(Self.record(Self.agent(silent.change)).agents.isEmpty)
    }

    /// The world's own prices: 30 a point for Opus, 14 for Fable, and Sonnet's is Opus's over 1.4. Home has no work on record.
    @Test func `each account the person sees says what a percent of its week buys, the session's own first`() throws {
        var world = FitWorld.work()
        world.add("Home", resets: FitWorld.saturday, [.init(-100, 13), .init(-5, 13)])
        world.add("Away", resets: FitWorld.sunday, hidden: true, [.init(-5, 40)])
        world.add("Other", resets: FitWorld.sunday, provider: .openai, [.init(-5, 40)])
        let week = Self.record([], world, week: FitWorld.week(FitWorld.saturday)).week
        #expect(week.map(\.of) == ["Home", "Work"])
        #expect(week[0] == BoardRecord.Week(of: "Home", nil))
        for (price, wanted) in [(week[1].fable, 14), (week[1].opus, 30), (week[1].sonnet, 30 / 1.4), (week[1].haiku, 30)] {
            #expect(abs(try #require(price) - wanted) < 1e-9)
        }
    }

    /// The week rose 2 points between -150 and -100 while the session rose 10, so 5 go with one.
    @Test func `the session's account says what it has left, and a limit whose reset has passed is whole again`() throws {
        var world = FitWorld()
        world.add("Studio", resets: FitWorld.friday, [
            .init(-200, 10, session: (10, 60)), .init(-150, 12, session: (20, 60)), .init(-100, 14, fable: 30, session: (30, 60)),
        ])
        let now = Int(FitWorld.now.timeIntervalSince1970) * 1000, studio = FitWorld.week(FitWorld.friday)
        let account = try #require(Self.record([], world, week: studio).account)
        #expect(account.name == "Studio" && account.now == now)
        #expect(account.week == .init(left: 86, resets: now + FitWorld.friday * 60_000))
        #expect(account.session == .init(left: 70, resets: now + 60 * 60_000, perWeek: 5))
        #expect(account.own == .init(model: "fable", left: 70, perWeek: 2))

        world.now = FitWorld.time(90)
        #expect(Self.record([], world, week: studio).account?.session == .init(left: 100, resets: now + 390 * 60_000, perWeek: 5))
        #expect(Self.record([], world).account == nil)
    }

    /// 1 January 2027 lies in the time that ends at the start of 4 January.
    @Test func `the time in which use counts by half says its end, and no other time does`() {
        var world = FitWorld()
        #expect(Self.record([], world).halfUntil == nil)
        world.now = Date(timeIntervalSince1970: 1_798_761_600)
        #expect(Self.record([], world).halfUntil == "2027-01-04T00:00:00Z")
    }
}
