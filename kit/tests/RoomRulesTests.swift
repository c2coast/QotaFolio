import Foundation
import Kit
import Testing

/// The Room's rules, each read back through the text the hub serves. Every post is written by hand as
/// the mod sends it, whole: the main loop and every agent of the session. The clock starts at 14:00:00 UTC on
/// 10 December 2026.
@Suite("The Room's rules")
struct RoomRulesTests {
    static let t0: Int64 = 1_796_911_200_000
    static func at(_ minute: Int, _ second: Int = 0) -> Int64 { t0 + Int64(minute * 60 + second) * 1000 }
    static let utc = TimeZone(identifier: "UTC")!

    static func post(_ session: String, _ agents: String...) -> SessionPost {
        let json = "{\"session\": \(session), \"agents\": [\(agents.joined(separator: ","))]}"
        return try! JSONDecoder().decode(SessionPost.self, from: Data(json.utf8))
    }

    static func agent(_ id: String, _ description: String, started: Int64, phase: String = "thinking", since: Int64? = nil,
                      parent: String = "main", more: String = "") -> String {
        """
        {"id": "\(id)", "kind": "subagent", "parent": "\(parent)", "description": "\(description)",
         "model": "claude-sonnet-5-5", "effort": "medium", "context": {"tokens": 20000, "window": 200000},
         "status": "running", "doing": {"phase": "\(phase)", "since": \(since ?? started)},
         "startedAt": \(started)\(more)}
        """
    }

    static func main(since: Int64, phase: String = "waiting") -> String {
        """
        {"id": "main", "kind": "main", "model": "claude-opus-5-5", "effort": "high",
         "context": {"tokens": 100000, "window": 1000000}, "status": "running",
         "doing": {"phase": "\(phase)", "since": \(since)}, "startedAt": \(t0)}
        """
    }

    static let alpha = #"{"id": "session-alpha", "name": "alpha"}"#
    static let beta = #"{"id": "session-beta", "name": "beta"}"#

    @Test("Two posts from one process leave one seat")
    func oneSeat() {
        var room = Room()
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0))), from: 100, at: Self.at(0))
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0)), Self.agent("a1", "Read the plan", started: Self.at(1))), from: 100, at: Self.at(1))
        #expect(room.text(for: [], agent: nil, width: nil, at: Self.at(2), zone: Self.utc) == """
            room · alpha · 14:02:00 · 1 agent: 1 at work
            lead · opus-5-5 high · 10% · waiting on its agent · 2m00s
              1 Read the plan · sonnet-5-5 medium · 10% · thinking · 1m00s

            """)
    }

    @Test("A new session on the same process replaces the seat, and its numbers start again")
    func newSession() {
        var room = Room()
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0)), Self.agent("a1", "Read the plan", started: Self.at(1))), from: 100, at: Self.at(1))
        _ = room.take(Self.post(Self.beta, Self.main(since: Self.at(5), phase: "thinking"), Self.agent("b1", "Write the hub", started: Self.at(6))), from: 100, at: Self.at(6))
        #expect(room.text(for: [100], agent: nil, width: nil, at: Self.at(6), zone: Self.utc) == """
            room · beta · 14:06:00 · 1 agent: 1 at work
            lead · opus-5-5 high · 10% · thinking · 1m00s
              1 Write the hub · sonnet-5-5 medium · 10% · thinking · 0s

            """)
    }

    @Test("A statement replaces the agent's last one whole, and lines left out are kept")
    func statements() {
        var room = Room()
        let line = #", "lines": [{"t": \#(Self.at(1, 30)), "kind": "said", "text": "The plan has three parts."}]"#
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0)), Self.agent("a1", "Read the plan", started: Self.at(1), more: line)), from: 100, at: Self.at(1))
        let tool = #"{"id": "a1", "kind": "subagent", "description": "Read the plan", "status": "running", "startedAt": \#(Self.at(1)), "doing": {"phase": "tool", "since": \#(Self.at(2)), "tool": {"name": "Read", "caption": "plans/build.md"}}}"#
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0)), tool), from: 100, at: Self.at(2))
        let expected = """
            1 Read the plan · ? · ctx – · running Read plans/build.md · 5s
            launched by lead at 14:01:00
            14:01:30  The plan has three parts.

            """
        #expect(room.text(for: [100], agent: "1", width: nil, at: Self.at(2, 5), zone: Self.utc) == expected)
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0)), tool.replacingOccurrences(of: "}}}", with: "}}, \"lines\": []}")), from: 100, at: Self.at(3))
        #expect(room.text(for: [100], agent: "1", width: nil, at: Self.at(2, 5), zone: Self.utc) == """
            1 Read the plan · ? · ctx – · running Read plans/build.md · 5s
            launched by lead at 14:01:00

            """)
    }

    @Test("A process that ends takes its seat with it")
    func processEnds() {
        var room = Room()
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0))), from: 100, at: Self.at(0))
        room.end(100)
        #expect(room.text(for: [100], agent: nil, width: nil, at: Self.at(1), zone: Self.utc) == "room: no Claude Code session is in the Room.\n")
    }

    /// The listing leaves an ended agent out at once. The cards still show it, as finished, until ten minutes after
    /// its end, and its number is never given again.
    @Test("An ended agent leaves the listing at once, stays on the cards ten minutes, and its number is never given again")
    func endedLeaves() {
        var room = Room()
        let done = #", "endedAt": \#(Self.at(3))}"#
        let a1 = Self.agent("a1", "Read the plan", started: Self.at(1)).replacingOccurrences(of: "\"running\"", with: "\"finished\"")
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0), phase: "idle"), String(a1.dropLast()) + done,
                                Self.agent("a2", "Write the hub", started: Self.at(2))), from: 100, at: Self.at(3))
        #expect(room.text(for: [100], agent: nil, width: nil, at: Self.at(12, 59), zone: Self.utc) == """
            room · alpha · 14:12:59 · 1 agent: 1 at work
            lead · opus-5-5 high · 10% · waiting on its agent · 12m59s
              2 Write the hub · sonnet-5-5 medium · 10% · thinking · 10m59s

            """)
        #expect(room.cards(for: [100], at: Self.at(12, 59)).cards.map(\.state) == [.finished, .working])
        // a1, which ended at 14:03, is gone ten minutes on, and Claude Code's list no longer names it.
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0), phase: "idle"), Self.agent("a2", "Write the hub", started: Self.at(2)),
                                Self.agent("a3", "Probe the socket", started: Self.at(13))), from: 100, at: Self.at(13))
        #expect(room.cards(for: [100], at: Self.at(13)).cards.map(\.state) == [.working, .working])
        #expect(room.text(for: [100], agent: nil, width: nil, at: Self.at(13), zone: Self.utc) == """
            room · alpha · 14:13:00 · 2 agents: 2 at work
            lead · opus-5-5 high · 10% · waiting on 2 of its agents · 13m00s
              2 Write the hub · sonnet-5-5 medium · 10% · thinking · 11m00s
              3 Probe the socket · sonnet-5-5 medium · 10% · thinking · 0s

            """)
    }

    /// Agent 1 finished, and agent 2, which it launched, still works. Agent 2 lists under the lead, the nearest
    /// agent above it that is listed, in launch order beside agent 3. Asked alone, it says who launched it.
    @Test("An agent at work whose parent has ended lists under its nearest listed ancestor")
    func orphan() {
        var room = Room()
        let a1 = Self.agent("a1", "Read the plan", started: Self.at(1)).replacingOccurrences(of: "\"running\"", with: "\"finished\"")
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0)), String(a1.dropLast()) + #", "endedAt": \#(Self.at(4))}"#,
                                Self.agent("a2", "Write the hub", started: Self.at(2), parent: "a1"),
                                Self.agent("a3", "Probe the socket", started: Self.at(3))), from: 100, at: Self.at(4))
        #expect(room.text(for: [100], agent: nil, width: nil, at: Self.at(5), zone: Self.utc) == """
            room · alpha · 14:05:00 · 2 agents: 2 at work
            lead · opus-5-5 high · 10% · waiting on 2 of its agents · 5m00s
              2 Write the hub · sonnet-5-5 medium · 10% · thinking · 3m00s
              3 Probe the socket · sonnet-5-5 medium · 10% · thinking · 2m00s

            """)
        #expect(room.text(for: [100], agent: "2", width: nil, at: Self.at(5), zone: Self.utc) == """
            2 Write the hub · sonnet-5-5 medium · 10% · thinking · 3m00s
            launched by 1 at 14:02:00

            """)
    }

    @Test("An agent whose turn ended, with agents of its own at work, waits on them, and is idle once they ended")
    func waitingOnOwn() {
        var room = Room()
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0), phase: "idle"), Self.agent("a1", "Read the plan", started: Self.at(1)),
                                Self.agent("a2", "Write the hub", started: Self.at(2))), from: 100, at: Self.at(2))
        #expect(room.text(for: [100], agent: nil, width: nil, at: Self.at(5), zone: Self.utc) == """
            room · alpha · 14:05:00 · 2 agents: 2 at work
            lead · opus-5-5 high · 10% · waiting on 2 of its agents · 5m00s
              1 Read the plan · sonnet-5-5 medium · 10% · thinking · 4m00s
              2 Write the hub · sonnet-5-5 medium · 10% · thinking · 3m00s

            """)
        let done = { (id: String, name: String, started: Int) in
            String(Self.agent(id, name, started: Self.at(started)).replacingOccurrences(of: "\"running\"", with: "\"finished\"").dropLast())
                + #", "endedAt": \#(Self.at(6))}"#
        }
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0), phase: "idle"), done("a1", "Read the plan", 1), done("a2", "Write the hub", 2)),
                      from: 100, at: Self.at(6))
        #expect(room.text(for: [100], agent: nil, width: nil, at: Self.at(7), zone: Self.utc) == """
            room · alpha · 14:07:00 · no agents
            lead · opus-5-5 high · 10% · idle · 7m00s

            """)
    }

    @Test("An agent that is not the lead and whose turn ended counts at work while its own agent works")
    func nestedWaiting() {
        var room = Room()
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0), phase: "idle"),
                                Self.agent("a1", "Read the plan", started: Self.at(1), phase: "idle").replacingOccurrences(of: "\"running\"", with: "\"idle\""),
                                Self.agent("a2", "Write the hub", started: Self.at(2), parent: "a1")), from: 100, at: Self.at(2))
        #expect(room.text(for: [100], agent: nil, width: nil, at: Self.at(3), zone: Self.utc) == """
            room · alpha · 14:03:00 · 2 agents: 2 at work
            lead · opus-5-5 high · 10% · waiting on its agent · 3m00s
              1 Read the plan · sonnet-5-5 medium · 10% · waiting on its agent · 2m00s
                2 Write the hub · sonnet-5-5 medium · 10% · thinking · 1m00s

            """)
    }

    /// A teammate in a pane posts from its own process. Its seat names its lead's session and its own
    /// name, and it shows in its lead's room on the lead's entry for it, whoever asks.
    @Test("A pane's seat fills its lead's entry for it, and its agents print under that entry")
    func pane() {
        var room = Room()
        let entry = #"{"id": "alice@team", "kind": "pane", "name": "alice", "status": "running", "startedAt": \#(Self.at(1))}"#
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(1)), entry), from: 100, at: Self.at(1))
        let paneSession = #"{"id": "session-alice", "name": "alice", "lead": "session-alpha", "member": "alice"}"#
        let own = #"""
            {"id": "main", "kind": "main", "model": "claude-sonnet-5-5", "effort": "low",
             "context": {"tokens": 60000, "window": 200000}, "status": "running",
             "doing": {"phase": "tool", "since": \#(Self.at(4)), "tool": {"name": "Bash", "caption": "Run the tests", "others": 0}},
             "startedAt": \#(Self.at(1)),
             "lines": [{"t": \#(Self.at(2)), "kind": "launched", "agent": "c1", "text": "Look at the logs"}]}
            """#
        _ = room.take(Self.post(paneSession, own, Self.agent("c1", "Look at the logs", started: Self.at(2), since: Self.at(4))), from: 200, at: Self.at(4))
        let list = """
            room · alpha · 14:04:05 · 2 agents: 2 at work
            lead · opus-5-5 high · 10% · waiting on its agent · 3m05s
              1 alice · sonnet-5-5 low · 30% · running Bash "Run the tests" · 5s
                2 Look at the logs · sonnet-5-5 medium · 10% · thinking · 5s

            """
        #expect(room.text(for: [300, 200], agent: nil, width: nil, at: Self.at(4, 5), zone: Self.utc) == list)
        #expect(room.text(for: [100], agent: nil, width: nil, at: Self.at(4, 5), zone: Self.utc) == list)
        #expect(room.text(for: [100], agent: "alice", width: nil, at: Self.at(4, 5), zone: Self.utc) == """
            1 alice · sonnet-5-5 low · 30% · running Bash "Run the tests" · 5s
            launched by lead at 14:01:00 · its agents: 2
            14:02:00  launched 2 "Look at the logs"

            """)
    }

    /// Measured with tools/standin team on Claude Code 2.1.334: the pane posts its thinking and writing before its
    /// first request comes back, with no model, effort or context, while the lead's post already holds the model and
    /// effort it launched the teammate with.
    @Test("A pane that has not yet said its model shows the model and effort its lead launched it with")
    func paneBeforeItsFirstAnswer() {
        var room = Room()
        let entry = #"{"id": "alice@team", "kind": "pane", "name": "alice", "model": "claude-haiku-5-5", "effort": "high", "status": "running", "startedAt": \#(Self.at(1))}"#
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(1)), entry), from: 100, at: Self.at(1))
        let paneSession = #"{"id": "session-alice", "lead": "session-alpha", "member": "alice"}"#
        let own = #"{"id": "main", "kind": "main", "status": "running", "doing": {"phase": "thinking", "since": \#(Self.at(1, 2))}, "startedAt": \#(Self.at(1))}"#
        _ = room.take(Self.post(paneSession, own), from: 200, at: Self.at(1, 2))
        #expect(room.text(for: [100], agent: nil, width: nil, at: Self.at(1, 5), zone: Self.utc) == """
            room · alpha · 14:01:05 · 1 agent: 1 at work
            lead · opus-5-5 high · 10% · waiting on its agent · 5s
              1 alice · haiku-5-5 high · ctx – · thinking · 3s

            """)
    }

    @Test("An asker under no seat gets every room, the most recently active first")
    func everyRoom() {
        var room = Room()
        _ = room.take(Self.post(Self.alpha, Self.main(since: Self.at(0))), from: 100, at: Self.at(0))
        _ = room.take(Self.post(Self.beta, Self.main(since: Self.at(1), phase: "calling")), from: 300, at: Self.at(1))
        #expect(room.text(for: [9001, 1], agent: nil, width: nil, at: Self.at(2), zone: Self.utc) == """
            room · beta · 14:02:00 · no agents
            lead · opus-5-5 high · 10% · waiting for the model · 1m00s

            room · alpha · 14:02:00 · no agents
            lead · opus-5-5 high · 10% · waiting · 2m00s

            """)
        #expect(room.text(for: [9001, 100, 1], agent: nil, width: nil, at: Self.at(2), zone: Self.utc) == """
            room · alpha · 14:02:00 · no agents
            lead · opus-5-5 high · 10% · waiting · 2m00s

            """)
    }

    @Test("A field the Room does not know is ignored, a word it does not know reads as unknown, and a missing one is nil")
    func lenient() {
        var room = Room()
        let odd = #"""
            {"id": "a1", "kind": "familiar", "status": "dozing", "startedAt": \#(Self.at(1)), "mood": "calm",
             "doing": {"phase": "musing", "since": \#(Self.at(1))},
             "lines": [{"t": \#(Self.at(1)), "kind": "sketched", "text": "A sketch of the hub.", "pen": "blue"},
                       {"t": \#(Self.at(2)), "kind": "compacted", "before": 180000, "after": 40000}]}
            """#
        _ = room.take(Self.post(#"{"id": "session-alpha", "terminal": "w0t1p0"}"#, odd), from: 100, at: Self.at(2))
        #expect(room.text(for: [100], agent: nil, width: nil, at: Self.at(2), zone: Self.utc) == """
            room · session- · 14:02:00 · 1 agent: 1 at work
            lead · ? · ctx – · unknown
              1 a1 · ? · ctx – · unknown · 1m00s

            """)
        #expect(room.text(for: [100], agent: "1", width: nil, at: Self.at(2), zone: Self.utc) == """
            1 a1 · ? · ctx – · unknown · 1m00s
            launched by lead at 14:01:00
            14:01:00  A sketch of the hub.
            14:02:00  compacted its context from 180k to 40k tokens

            """)
    }
}
