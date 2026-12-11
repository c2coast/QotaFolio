import Foundation
import Kit
import Testing

/// Each post says the whole Room, and the seat becomes what it says. Every post is written by hand as the mod sends
/// it, from process 100. The clock starts at 14:00:00 UTC on 10 December 2026. The main
/// loop says no context, so its row says `ctx –`.
@Suite("A post that says the whole Room")
struct RoomWholeTests {
    static let t0: Int64 = 1_796_911_200_000
    static func at(_ minute: Int, _ second: Int = 0) -> Int64 { t0 + Int64(minute * 60 + second) * 1000 }
    static let utc = TimeZone(identifier: "UTC")!

    /// Session alpha, as the copy of the mod loaded at `loaded` says it. Nil leaves `loaded` out.
    static func alpha(loaded: Int64? = 1, more: String = "") -> String {
        #"{"id": "session-alpha", "name": "alpha"\#(loaded.map { ", \"loaded\": \($0)" } ?? "")\#(more)}"#
    }

    static func post(_ session: String, _ agents: String...) -> SessionPost {
        let json = #"{"session": \#(session), "agents": [\#(agents.joined(separator: ","))]}"#
        return try! JSONDecoder().decode(SessionPost.self, from: Data(json.utf8))
    }

    static let main = #"""
        {"id": "main", "kind": "main", "model": "claude-opus-5-5", "effort": "high", "status": "running",
         "doing": {"phase": "waiting", "since": \#(t0)}, "startedAt": \#(t0)}
        """#

    /// An agent of the main loop that started, and began thinking, at minute `started`. `more` adds fields at its end.
    static func agent(_ id: String, _ description: String, started: Int, status: String = "running", more: String = "") -> String {
        #"""
        {"id": "\#(id)", "kind": "subagent", "parent": "main", "description": "\#(description)", "model": "claude-sonnet-5-5",
         "effort": "medium", "status": "\#(status)", "doing": {"phase": "thinking", "since": \#(at(started))},
         "startedAt": \#(at(started))\#(more)}
        """#
    }

    static func list(_ room: Room, at now: Int64) -> String { room.text(for: [100], agent: nil, width: nil, at: now, zone: utc) }
    static func states(_ room: Room, at now: Int64) -> [State] { room.cards(for: [100], at: now).cards.map(\.state) }

    @Test("A post replaces the seat: an agent at work that it does not name leaves at once")
    func replaces() {
        var room = Room()
        let first = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a1", "Read the plan", started: 1),
                                        Self.agent("a2", "Write the hub", started: 2)), from: 100, at: Self.at(2))
        let second = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a2", "Write the hub", started: 2)), from: 100, at: Self.at(3))
        #expect([first, second] == [Taken(), Taken()])
        #expect(Self.list(room, at: Self.at(3)) == """
            room · alpha · 14:03:00 · 1 agent: 1 at work
            lead · opus-5-5 high · ctx – · waiting on its agent · 3m00s
              2 Write the hub · sonnet-5-5 medium · ctx – · thinking · 1m00s

            """)
        #expect(Self.states(room, at: Self.at(3)) == [.working])
    }

    /// Claude Code's list forgets an ended agent about 35 seconds after its end, so the mod stops naming it. The
    /// cards show it until ten minutes after its end, and the listing never does.
    @Test("An ended agent that a post stops naming stays on the cards until ten minutes after its end")
    func endedStays() {
        var room = Room()
        _ = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a1", "Read the plan", started: 1, status: "finished", more: #", "endedAt": \#(Self.at(3))"#),
                                Self.agent("a2", "Write the hub", started: 2)), from: 100, at: Self.at(3))
        _ = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a2", "Write the hub", started: 2)), from: 100, at: Self.at(4))
        #expect(Self.states(room, at: Self.at(4)) == [.finished, .working])
        #expect(Self.states(room, at: Self.at(12, 59)) == [.finished, .working])
        #expect(Self.states(room, at: Self.at(13)) == [.working])
        #expect(Self.list(room, at: Self.at(4)) == """
            room · alpha · 14:04:00 · 1 agent: 1 at work
            lead · opus-5-5 high · ctx – · waiting on its agent · 4m00s
              2 Write the hub · sonnet-5-5 medium · ctx – · thinking · 2m00s

            """)
    }

    @Test("An agent resumed after the list forgot it is listed again, under the number it had")
    func resumed() {
        var room = Room()
        _ = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a1", "Read the plan", started: 1, status: "finished", more: #", "endedAt": \#(Self.at(3))"#),
                                Self.agent("a2", "Write the hub", started: 2)), from: 100, at: Self.at(3))
        _ = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a2", "Write the hub", started: 2)), from: 100, at: Self.at(4))
        _ = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a2", "Write the hub", started: 2),
                                Self.agent("a1", "Read the plan", started: 5)), from: 100, at: Self.at(5))
        #expect(Self.list(room, at: Self.at(5)) == """
            room · alpha · 14:05:00 · 2 agents: 2 at work
            lead · opus-5-5 high · ctx – · waiting on 2 of its agents · 5m00s
              2 Write the hub · sonnet-5-5 medium · ctx – · thinking · 3m00s
              1 Read the plan · sonnet-5-5 medium · ctx – · thinking · 0s

            """)
    }

    @Test("An ended row with no end takes the end its seat held, else the post's time, so the ten-minute rule ends it")
    func endedWithoutAnEnd() {
        var room = Room()
        _ = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a1", "Read the plan", started: 1)), from: 100, at: Self.at(1))
        _ = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a1", "Read the plan", started: 1, status: "finished")), from: 100, at: Self.at(2))
        #expect(Self.states(room, at: Self.at(11, 59)) == [.finished])
        #expect(Self.states(room, at: Self.at(12)) == [])

        var held = Room()
        _ = held.take(Self.post(Self.alpha(), Self.main, Self.agent("a1", "Read the plan", started: 1, status: "failed", more: #", "endedAt": \#(Self.at(1))"#)),
                      from: 100, at: Self.at(1))
        _ = held.take(Self.post(Self.alpha(), Self.main, Self.agent("a1", "Read the plan", started: 1, status: "failed")), from: 100, at: Self.at(5))
        #expect(Self.states(held, at: Self.at(10, 59)) == [.failed(reason: nil)])
        #expect(Self.states(held, at: Self.at(11)) == [])
    }

    static func line(_ n: Int) -> String { #"{"t": \#(at(1, n)), "kind": "said", "text": "Line \#(n)."}"# }

    static func one(_ room: Room, at now: Int64) -> String { room.text(for: [100], agent: "1", width: nil, at: now, zone: utc) }

    /// A row's `text` counts the changes to its lines. A row with no `lines` keeps the lines the seat holds, and the
    /// app wants them when the count they came with is not the row's. No row held counts 0 with no lines.
    @Test("A row with no lines keeps the lines held, and the app wants an agent's lines when their count is not the row's")
    func lines() {
        var room = Room()
        let two = #", "text": 2, "lines": [\#(Self.line(1)), \#(Self.line(2))]"#
        let a1 = { (more: String) in Self.agent("a1", "Read the plan", started: 1, more: more) }
        #expect(room.take(Self.post(Self.alpha(), Self.main, a1(two)), from: 100, at: Self.at(1)) == Taken())
        #expect(room.take(Self.post(Self.alpha(), Self.main, a1(#", "text": 2"#)), from: 100, at: Self.at(2)) == Taken())
        #expect(room.take(Self.post(Self.alpha(), Self.main, a1(#", "text": 3"#)), from: 100, at: Self.at(3)) == Taken(want: ["a1"]))
        #expect(Self.one(room, at: Self.at(3)) == """
            1 Read the plan · sonnet-5-5 medium · ctx – · thinking · 2m00s
            launched by lead at 14:01:00
            14:01:01  Line 1.
            14:01:02  Line 2.

            """)
        let three = #", "text": 3, "lines": [\#(Self.line(1)), \#(Self.line(2)), \#(Self.line(3))]"#
        #expect(room.take(Self.post(Self.alpha(), Self.main, a1(three)), from: 100, at: Self.at(4)) == Taken())
        #expect(Self.one(room, at: Self.at(4)) == """
            1 Read the plan · sonnet-5-5 medium · ctx – · thinking · 3m00s
            launched by lead at 14:01:00
            14:01:01  Line 1.
            14:01:02  Line 2.
            14:01:03  Line 3.

            """)
        let more = room.take(Self.post(Self.alpha(), Self.main, a1(#", "text": 3"#), Self.agent("a2", "Write the hub", started: 5, more: #", "text": 1"#),
                                       Self.agent("a3", "Probe the socket", started: 5)), from: 100, at: Self.at(5))
        #expect(more == Taken(want: ["a2"]))
        let beta = #"{"id": "session-beta", "name": "beta", "loaded": 1}"#
        // A new session on the process starts a new seat, which holds no lines.
        #expect(room.take(Self.post(beta, Self.main, a1(#", "text": 3"#)), from: 100, at: Self.at(6)) == Taken(want: ["a1"]))
    }

    /// A copy of the mod loaded again knows none of an agent's earlier lines, so its row says the count 0 and no lines.
    /// The seat holds two lines of a1 from the copy before, and keeps them.
    @Test("A row whose count of changes is 0 has no lines to send: the seat keeps the lines it holds, and wants none")
    func noLinesOfItsOwn() {
        var room = Room()
        let two = #", "text": 2, "lines": [\#(Self.line(1)), \#(Self.line(2))]"#
        _ = room.take(Self.post(Self.alpha(loaded: 1), Self.main, Self.agent("a1", "Read the plan", started: 1, more: two)), from: 100, at: Self.at(1))
        let again = room.take(Self.post(Self.alpha(loaded: 2), Self.main, Self.agent("a1", "Read the plan", started: 1, more: #", "text": 0"#)),
                              from: 100, at: Self.at(2))
        #expect(again == Taken())
        #expect(Self.one(room, at: Self.at(2)) == """
            1 Read the plan · sonnet-5-5 medium · ctx – · thinking · 1m00s
            launched by lead at 14:01:00
            14:01:01  Line 1.
            14:01:02  Line 2.

            """)
    }

    /// After a reload two copies of the mod post for a while. The seat has one writer: the newest copy. A post that
    /// says no `loaded` is from a copy older than any that says one.
    @Test("A post from an older copy of the mod than the seat's changes nothing, and is answered as older")
    func older() {
        var room = Room()
        _ = room.take(Self.post(Self.alpha(loaded: 2000), Self.main, Self.agent("a1", "Read the plan", started: 1)), from: 100, at: Self.at(1))
        let limits = #", "limits": [{"kind": "seven_day", "resetsAt": "2026-12-13T10:00:00Z"}]"#
        #expect(room.take(Self.post(Self.alpha(loaded: 1000, more: limits), Self.main), from: 100, at: Self.at(2)) == Taken(older: true))
        #expect(room.take(Self.post(Self.alpha(loaded: nil), Self.main), from: 100, at: Self.at(3)) == Taken(older: true))
        #expect(room.week(of: 100) == .unknown)
        #expect(Self.list(room, at: Self.at(3)) == """
            room · alpha · 14:03:00 · 1 agent: 1 at work
            lead · opus-5-5 high · ctx – · waiting on its agent · 3m00s
              1 Read the plan · sonnet-5-5 medium · ctx – · thinking · 2m00s

            """)
        #expect(room.take(Self.post(Self.alpha(loaded: 2000), Self.main), from: 100, at: Self.at(4)) == Taken())
        #expect(room.take(Self.post(Self.alpha(loaded: 3000), Self.main), from: 100, at: Self.at(5)) == Taken())
        #expect(room.take(Self.post(Self.alpha(loaded: 2000), Self.main), from: 100, at: Self.at(6)) == Taken(older: true))
        #expect(Self.list(room, at: Self.at(6)) == """
            room · alpha · 14:06:00 · no agents
            lead · opus-5-5 high · ctx – · waiting · 6m00s

            """)
    }

    /// The post names a1, so Claude Code's list still holds it, and only its row is at fault: an end before 1970.
    /// The seat keeps the row it held. At 14:03:00 a1 has thought for two minutes and a2 for one.
    @Test("A row that does not read changes nothing: the agent it names keeps the row its seat held, and its number")
    func unreadRow() {
        var room = Room()
        _ = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a1", "Read the plan", started: 1),
                                Self.agent("a2", "Write the hub", started: 2)), from: 100, at: Self.at(2))
        let post = Self.post(Self.alpha(), Self.main, Self.agent("a1", "Read the plan", started: 1, more: #", "endedAt": -1"#),
                             Self.agent("a2", "Write the hub", started: 2))
        #expect(post.refused.map(\.id) == ["a1"])
        _ = room.take(post, from: 100, at: Self.at(3))
        #expect(Self.list(room, at: Self.at(3)) == """
            room · alpha · 14:03:00 · 2 agents: 2 at work
            lead · opus-5-5 high · ctx – · waiting on 2 of its agents · 3m00s
              1 Read the plan · sonnet-5-5 medium · ctx – · thinking · 2m00s
              2 Write the hub · sonnet-5-5 medium · ctx – · thinking · 1m00s

            """)
    }

    /// a1 ended at 14:02 with two lines, and left at 14:12, ten minutes on. Resumed in the very next post, its row
    /// says the count 2 again and no lines. The seat holds none of its lines any more, so it wants them.
    @Test("The lines of an agent that left are gone with it: resumed with the count it had, its lines are wanted")
    func countLeavesWithItsAgent() {
        var room = Room()
        let ended = #", "text": 2, "lines": [\#(Self.line(1)), \#(Self.line(2))], "endedAt": \#(Self.at(2))"#
        _ = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a1", "Read the plan", started: 1, status: "finished", more: ended)),
                      from: 100, at: Self.at(2))
        let left = room.leave(at: Self.at(12))
        #expect(left)
        let resumed = room.take(Self.post(Self.alpha(), Self.main, Self.agent("a1", "Read the plan", started: 13, more: #", "text": 2"#)),
                                from: 100, at: Self.at(13))
        #expect(resumed == Taken(want: ["a1"]))
    }
}
