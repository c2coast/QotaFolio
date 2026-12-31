import Foundation
import Kit
import Testing

/// What a post spent, on figures that the real Claude Code said, 2.1.332 and 2.1.346, in the design report's section 3:
/// a conversation of $0.6064 with agents of $0.0961 and $0.0481, a `/clear` and one turn to $0.3948, a `/resume` of the
/// first conversation and one turn to $0.6729, a compaction of $0.146, an agent resumed from $0.0617 to $0.0961, and a
/// failed agent at $0. Every post is written by hand as the mod sends it. The clock starts at 14:00:00 UTC on 10 December
/// 2026, and the session's week resets at 10:00 UTC on 13 December, 1 797 156 000 s since 1970.
@Suite("What a post spent")
struct RoomSpentTests {
    static let t0: Int64 = 1_796_911_200_000
    static func at(_ second: Int) -> Int64 { t0 + Int64(second) * 1000 }
    static func date(_ second: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(at(second)) / 1000) }
    static let week = ResetTime(Date(timeIntervalSince1970: 1_797_156_000))
    static let limits = #"[{"kind": "seven_day", "resetsAt": "2026-12-13T10:00:00.000Z"}]"#
    static let opus = "claude-opus-5-5", sonnet = "claude-sonnet-5-5", haiku = "claude-haiku-5-5"

    /// The posts of a process into a Room. `become` makes the posts after it another process's, in the same Room.
    struct Seat {
        var room = Room()
        var pid: Int32
        var session: String
        var teammate: String? = nil

        mutating func become(_ pid: Int32, _ session: String, teammate: String?) {
            (self.pid, self.session, self.teammate) = (pid, session, teammate)
        }

        /// A post at `second`, from the copy of the mod loaded at `loaded`, of the main loop on `main` and `agents`, with
        /// the turns of `work` when it carries any.
        mutating func post(_ second: Int, _ conversation: String?, _ cost: Double?, loaded: Int = 1, main: String = opus, work: [String]? = nil, _ agents: String...) -> Taken {
            var said = [#""id": "\#(session)", "loaded": \#(loaded), "limits": \#(limits)"#]
            if let teammate { said.append(#""teammate": "\#(teammate)""#) }
            if let conversation { said.append(#""conversation": "\#(conversation)""#) }
            if let cost { said.append(#""cost": \#(cost)"#) }
            let main = #"{"id": "main", "kind": "main", "model": "\#(main)", "status": "running", "startedAt": \#(t0)}"#
            let work = work.map { #", "work": [\#($0.joined(separator: ", "))]"# } ?? ""
            let json = #"{"session": {\#(said.joined(separator: ", "))}, "agents": [\#(([main] + agents).joined(separator: ", "))]\#(work)}"#
            return room.take(try! JSONDecoder().decode(SessionPost.self, from: Data(json.utf8)), from: pid, at: at(second))
        }
    }

    /// An agent's row. `ended` is the second it ended, for a status that has ended. `resumed` is said only when it is true.
    static func agent(
        _ id: String, _ model: String, _ cost: Double?, _ status: String = "running", started: Int = 1, ended: Int? = nil, kind: String = "subagent", resumed: Bool = false
    ) -> String {
        #"{"id": "\#(id)", "kind": "\#(kind)", "parent": "main", "model": "\#(model)", "effort": "high", "status": "\#(status)", "startedAt": \#(at(started))"#
            + (ended.map { #", "endedAt": \#(at($0))"# } ?? "") + (cost.map { #", "cost": \#($0)"# } ?? "")
            + (resumed ? #", "resumed": true"# : "") + "}"
    }

    static func run(_ id: String, _ model: String, started: Int, ended: Int, _ dollars: Double) -> AgentRun {
        AgentRun(agent: id, model: model, effort: "high", startedAt: date(started), endedAt: date(ended), dollars: dollars)
    }

    /// Whether a post spent these dollars, each to within a billionth, and finished these agents.
    static func spent(_ taken: Taken, _ dollars: [String: Double], finished: [AgentRun] = []) -> Bool {
        let said = taken.spent?.dollars ?? [:]
        return Set(said.keys) == Set(dollars.keys) && said.allSatisfy { abs($0.value - dollars[$0.key]!) < 1e-9 }
            && (taken.spent?.finished ?? []) == finished
    }

    @Test("The first post of a seat spends nothing, and says each agent it finds ended with a cost")
    func firstPost() {
        var seat = Seat(pid: 100, session: "s")
        let first = seat.post(5, "c1", 0.6064, Self.agent("a1", Self.sonnet, 0.0961, "finished", ended: 4), Self.agent("a2", Self.haiku, 0.0481))
        #expect(first.spent == Spent(at: Self.date(5), week: Self.week, dollars: [:], finished: [Self.run("a1", Self.sonnet, started: 1, ended: 4, 0.0961)]))
        var quiet = Seat(pid: 101, session: "t")
        #expect(quiet.post(5, "c1", 0.6064, Self.agent("a2", Self.haiku, 0.0481)) == Taken())
    }

    /// The conversation rises from 0 to $0.6064, a1 from 0 to $0.0961 and a2 from 0 to $0.0481, and both end. The main
    /// loop's part is 0.6064 − 0.0961 − 0.0481 = 0.4622.
    @Test("A rise is shared out by model: each agent its own rise, and the main loop what is left")
    func rise() {
        var seat = Seat(pid: 100, session: "s")
        #expect(seat.post(1, "c1", 0, Self.agent("a1", Self.sonnet, 0), Self.agent("a2", Self.haiku, 0)) == Taken())
        let second = seat.post(60, "c1", 0.6064, Self.agent("a1", Self.sonnet, 0.0961, "finished", ended: 40),
                               Self.agent("a2", Self.haiku, 0.0481, "finished", started: 2, ended: 50))
        #expect(Self.spent(second, [Self.opus: 0.4622, Self.sonnet: 0.0961, Self.haiku: 0.0481],
                           finished: [Self.run("a1", Self.sonnet, started: 1, ended: 40, 0.0961), Self.run("a2", Self.haiku, started: 2, ended: 50, 0.0481)]))
        #expect(second.spent?.at == Self.date(60))
        #expect(second.spent?.week == Self.week)
    }

    /// After the rise above: a `/clear` makes conversation c2 at $0, and a1 and a2 read $0. One turn brings it to $0.3948.
    /// A `/resume` of c1 swaps in its stored $0.6064, and one turn brings it to $0.6729, so the turn spent $0.0665. In all,
    /// $0.6064 + $0.3948 + $0.0665 = $1.0677 was spent, and the stored $0.6064 is counted once.
    @Test("A /clear and an in-process /resume each start over, and the resumed conversation's stored total is counted once")
    func clearThenResume() {
        var seat = Seat(pid: 100, session: "s")
        let ended = [Self.agent("a1", Self.sonnet, 0.0961, "finished", ended: 40), Self.agent("a2", Self.haiku, 0.0481, "finished", ended: 50)]
        let cleared = [Self.agent("a1", Self.sonnet, 0, "finished", ended: 40), Self.agent("a2", Self.haiku, 0, "finished", ended: 50)]
        var all: [Taken] = []
        all.append(seat.post(1, "c1", 0, Self.agent("a1", Self.sonnet, 0), Self.agent("a2", Self.haiku, 0)))
        all.append(seat.post(60, "c1", 0.6064, ended[0], ended[1]))
        let clear = seat.post(70, "c2", 0, cleared[0], cleared[1])
        let turn = seat.post(90, "c2", 0.3948, cleared[0], cleared[1])
        let resume = seat.post(100, "c1", 0.6064, ended[0], ended[1])
        let after = seat.post(120, "c1", 0.6729, ended[0], ended[1])
        #expect(clear == Taken())
        #expect(Self.spent(turn, [Self.opus: 0.3948]))
        #expect(resume == Taken())
        #expect(Self.spent(after, [Self.opus: 0.0665]))
        all += [clear, turn, resume, after]
        let total = all.compactMap(\.spent).flatMap(\.dollars.values).reduce(0, +)
        #expect(abs(total - 1.0677) < 1e-9)
    }

    @Test("A compaction's cost is the main loop's, though no agent and no step says it")
    func compaction() {
        var seat = Seat(pid: 100, session: "s")
        _ = seat.post(1, "c1", 0.4)
        #expect(Self.spent(seat.post(30, "c1", 0.546), [Self.opus: 0.146]))
    }

    /// aec322 ends at $0.0617, leaves Claude Code's list, is resumed at $0.07 and ends again at $0.0961. The main loop
    /// spends nothing, so the conversation rises as the agent does.
    @Test("An agent that ends, leaves the list and is resumed is read against its held cost, and is finished each time it ends")
    func resumedAgent() {
        var seat = Seat(pid: 100, session: "s")
        _ = seat.post(1, "c1", 0.2, Self.agent("aec322", Self.sonnet, 0.03))
        let first = seat.post(60, "c1", 0.2317, Self.agent("aec322", Self.sonnet, 0.0617, "finished", ended: 60))
        let gone = seat.post(100, "c1", 0.2317)
        let again = seat.post(200, "c1", 0.24, Self.agent("aec322", Self.sonnet, 0.07))
        let second = seat.post(300, "c1", 0.2661, Self.agent("aec322", Self.sonnet, 0.0961, "finished", ended: 290))
        #expect(Self.spent(first, [Self.sonnet: 0.0317], finished: [Self.run("aec322", Self.sonnet, started: 1, ended: 60, 0.0617)]))
        #expect(gone == Taken())
        #expect(Self.spent(again, [Self.sonnet: 0.0083]))
        #expect(Self.spent(second, [Self.sonnet: 0.0261], finished: [Self.run("aec322", Self.sonnet, started: 1, ended: 290, 0.0961)]))
    }

    /// aec322 ends at $0.0617 at 1:00 and leaves Claude Code's list. Its row leaves the Room ten minutes after its end, at
    /// 11:00, and it is resumed at 13:20 at $0.07, while the conversation rises from $0.2317 to $0.24. The rise of
    /// $0.0083 is all the agent's: had it been read against $0, Sonnet would get $0.07 and the main loop −$0.0617.
    @Test("An agent resumed after its row left the Room is read against the cost it last said")
    func resumedLong() {
        var seat = Seat(pid: 100, session: "s")
        _ = seat.post(1, "c1", 0.2, Self.agent("aec322", Self.sonnet, 0.03))
        _ = seat.post(60, "c1", 0.2317, Self.agent("aec322", Self.sonnet, 0.0617, "finished", ended: 60))
        #expect(seat.post(100, "c1", 0.2317) == Taken())
        #expect(seat.post(700, "c1", 0.2317) == Taken())
        #expect(Self.spent(seat.post(800, "c1", 0.24, Self.agent("aec322", Self.sonnet, 0.07)), [Self.sonnet: 0.0083]))
    }

    /// The app starts while a Haiku agent, launched at 0:00, is idle and off Claude Code's list, at $3.30. Its seat's first
    /// post, at 0:10, says $5.00. At 1:00 the agent is resumed: the list says it at $3.30 again, and the conversation at
    /// $5.30, so the main loop spent the $0.30. At 2:00 the agent says $3.45 and the conversation $5.50.
    @Test("An agent at work before the seat's memory began, which no post named, is read from the cost it first says")
    func agentBeforeTheStart() {
        var seat = Seat(pid: 100, session: "s")
        #expect(seat.post(10, "c1", 5.0) == Taken())
        #expect(Self.spent(seat.post(60, "c1", 5.3, Self.agent("old", Self.haiku, 3.3, started: 0)), [Self.opus: 0.3]))
        #expect(Self.spent(seat.post(120, "c1", 5.5, Self.agent("old", Self.haiku, 3.45, started: 0)), [Self.haiku: 0.15, Self.opus: 0.05]))
    }

    /// The app starts while a Haiku agent that has cost $3.30 is off Claude Code's list, and the seat's first post, at 0:10,
    /// says $5.00. At 0:55 the agent is resumed. Claude Code gives it a new start, 0:55, and its whole past cost: at 1:00 it
    /// says $3.35 and the conversation $5.05. Read against $0, as an agent launched then is, Haiku would get $3.35 and the
    /// main loop −$3.30. It starts from $3.35, so the $0.05 of that post is the main loop's. At 2:00 the agent says $3.45
    /// and the conversation $5.20: $0.10 is the agent's and $0.05 the main loop's.
    @Test("An agent resumed after the app restarted, which Claude Code gives a new start, is read from the cost it first says")
    func resumedAfterARestart() {
        var seat = Seat(pid: 100, session: "s")
        #expect(seat.post(10, "c1", 5.0) == Taken())
        #expect(Self.spent(seat.post(60, "c1", 5.05, Self.agent("aec322", Self.haiku, 3.35, started: 55, resumed: true)), [Self.opus: 0.05]))
        #expect(Self.spent(seat.post(120, "c1", 5.2, Self.agent("aec322", Self.haiku, 3.45, started: 55, resumed: true)), [Self.haiku: 0.1, Self.opus: 0.05]))
    }

    /// As in `resumedLong`, but Claude Code gives the resumed agent a new start, 13:15, and the row says that it was resumed.
    /// The seat holds the $0.0617 it last said, so its part is 0.07 − 0.0617 = $0.0083, as it was before a row could say so.
    @Test("An agent resumed with no restart between is read against the cost it last said, whether or not its row says it was resumed", arguments: [true, false])
    func resumedWithNoRestart(says: Bool) {
        var seat = Seat(pid: 100, session: "s")
        _ = seat.post(1, "c1", 0.2, Self.agent("aec322", Self.sonnet, 0.03))
        _ = seat.post(60, "c1", 0.2317, Self.agent("aec322", Self.sonnet, 0.0617, "finished", ended: 60))
        #expect(seat.post(700, "c1", 0.2317) == Taken())
        #expect(Self.spent(seat.post(800, "c1", 0.24, Self.agent("aec322", Self.sonnet, 0.07, started: 795, resumed: says)), [Self.sonnet: 0.0083]))
    }

    /// A `/resume` at 0:50 swaps in c1's stored $2.00. An agent of c1, launched at 0:01 and not on the list then, is
    /// resumed and says $1.50 at 1:20, with the conversation at $2.10; at 1:30 it says $1.55, with the conversation at $2.20.
    @Test("After a /resume, an agent of the resumed conversation that no post named is read from the cost it first says")
    func agentBeforeTheResume() {
        var seat = Seat(pid: 100, session: "s")
        _ = seat.post(1, "c2", 0.4)
        #expect(seat.post(50, "c1", 2.0) == Taken())
        #expect(Self.spent(seat.post(80, "c1", 2.1, Self.agent("old", Self.haiku, 1.5, started: 1)), [Self.opus: 0.1]))
        #expect(Self.spent(seat.post(90, "c1", 2.2, Self.agent("old", Self.haiku, 1.55, started: 1)), [Self.haiku: 0.05, Self.opus: 0.05]))
    }

    /// a1 ends at 1:00 at $0.05, and Claude Code keeps it on its list, as an interactive session does. Its row leaves the
    /// Room at 11:00, and the posts at 11:40 and 11:41 still name it, ended at 1:00.
    @Test("An ended agent that the list still names after its row left the Room is not finished again")
    func endedLongAgo() {
        var seat = Seat(pid: 100, session: "s")
        _ = seat.post(1, "c1", 0.1, Self.agent("a1", Self.sonnet, 0.02))
        let ended = Self.agent("a1", Self.sonnet, 0.05, "finished", ended: 60)
        #expect(Self.spent(seat.post(60, "c1", 0.2, ended), [Self.sonnet: 0.03, Self.opus: 0.07], finished: [Self.run("a1", Self.sonnet, started: 1, ended: 60, 0.05)]))
        #expect(seat.post(700, "c1", 0.2, ended) == Taken())
        #expect(seat.post(701, "c1", 0.2, ended) == Taken())
    }

    @Test("A failed agent at $0, and one that says no cost, finish nothing and spend nothing")
    func failedAgent() {
        var seat = Seat(pid: 100, session: "s")
        _ = seat.post(1, "c1", 0.1, Self.agent("f1", Self.sonnet, 0), Self.agent("f2", Self.sonnet, nil))
        let failed = seat.post(30, "c1", 0.15, Self.agent("f1", Self.sonnet, 0, "failed", ended: 20), Self.agent("f2", Self.sonnet, nil, "failed", ended: 25))
        #expect(Self.spent(failed, [Self.opus: 0.05]))
    }

    /// The mod reads the list, then the conversation's cost. At 0:30 it reads a1 at $0.02, and the conversation at $0.12,
    /// by which time a1 was at $0.06 and the main loop at $0.06. At 0:31 nothing more was spent, and a1 reads $0.06.
    @Test("Skew between the two reads gives the main loop a part below zero for one post, and the next evens it out")
    func skew() {
        var seat = Seat(pid: 100, session: "s")
        _ = seat.post(1, "c1", 0, Self.agent("a1", Self.sonnet, 0))
        let early = seat.post(30, "c1", 0.12, Self.agent("a1", Self.sonnet, 0.02))
        let late = seat.post(31, "c1", 0.12, Self.agent("a1", Self.sonnet, 0.06))
        #expect(Self.spent(early, [Self.opus: 0.10, Self.sonnet: 0.02]))
        #expect(Self.spent(late, [Self.opus: -0.04, Self.sonnet: 0.04]))
    }

    /// The copy loaded at 1 says no costs. The copy loaded at 2 takes over at $0.9 with a1 at $0.3, the old copy posts
    /// once more, and the new one says $1.0 with a1 at $0.35.
    @Test("A copy of the mod that says costs, taking over from one that did not, starts over, and the old copy spends nothing")
    func newMod() {
        var seat = Seat(pid: 100, session: "s")
        #expect(seat.post(1, nil, nil, loaded: 1, Self.agent("a1", Self.sonnet, nil)) == Taken())
        #expect(seat.post(2, nil, nil, loaded: 1, Self.agent("a1", Self.sonnet, nil)) == Taken())
        #expect(seat.post(3, "c1", 0.9, loaded: 2, Self.agent("a1", Self.sonnet, 0.3)) == Taken())
        #expect(seat.post(4, nil, nil, loaded: 1, Self.agent("a1", Self.sonnet, nil)) == Taken(older: true))
        #expect(Self.spent(seat.post(5, "c1", 1.0, loaded: 2, Self.agent("a1", Self.sonnet, 0.35)), [Self.opus: 0.05, Self.sonnet: 0.05]))
    }

    @Test("A post that says no conversation, or a cost that fell in one conversation, starts over")
    func startsOver() {
        var seat = Seat(pid: 100, session: "s")
        _ = seat.post(1, "c1", 0.5)
        #expect(seat.post(2, nil, 0.6) == Taken())
        #expect(seat.post(3, "c1", 0.7) == Taken())
        #expect(seat.post(4, "c1", 0.4) == Taken())
        #expect(Self.spent(seat.post(5, "c1", 0.45), [Self.opus: 0.05]))
    }

    /// The lead's post names its teammate's pane, with no cost. The pane is a process of its own, on Sonnet, with its own
    /// conversation, which rises by $0.3 while the lead's rises by $0.1.
    @Test("A teammate in a pane of its own spends in its own seat, and its lead's row for it spends nothing")
    func paneTeammate() {
        var seat = Seat(pid: 100, session: "lead")
        let row = Self.agent("worker@team", Self.sonnet, nil, kind: "pane")
        _ = seat.post(1, "c1", 0.1, row)
        seat.become(200, "pane", teammate: "worker@team")
        _ = seat.post(1, "p1", 0, main: Self.sonnet)
        seat.become(100, "lead", teammate: nil)
        #expect(Self.spent(seat.post(30, "c1", 0.2, row), [Self.opus: 0.1]))
        seat.become(200, "pane", teammate: "worker@team")
        #expect(Self.spent(seat.post(30, "p1", 0.3, main: Self.sonnet), [Self.sonnet: 0.3]))
    }
}
