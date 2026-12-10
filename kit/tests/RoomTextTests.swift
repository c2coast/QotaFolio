import Foundation
import Kit
import Testing

/// The worked examples of `room-as-built.md`, section 2: a session three levels deep with ten agents,
/// asked at 14:32:05 UTC on 10 December 2026. The post is `fixtures/room/three-levels.json`, written by
/// hand, its agents in no particular order. The texts below are the report's, written out by hand, with
/// four changes that make its examples agree with one another:
///
/// - Agent 9 starts at 14:26:50, between agents 8 and 10, because numbers follow launch order. So it
///   finished "after 3m12s", not "after 6m40s".
/// - Agent 8 failed at 14:29:12, the time of its parent's line, so the list says "2m ago", not "40s ago".
/// - The block agent 6 is writing reads "changed. So a quiet…", not "changed, so a quiet…", so that its
///   first sentence is the one the list quotes.
/// - Agent 9's answer reads "asked for. They are…", not "asked for: tools/…", so that its first sentence
///   is the one the list quotes.
@Suite("The Room's text, three levels deep")
struct RoomTextTests {
    static let now: Int64 = 1_796_913_125_000
    static let utc = TimeZone(identifier: "UTC")!
    static let room: Room = {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "fixtures/room/three-levels.json")
        let post = try! JSONDecoder().decode(SessionPost.self, from: Data(contentsOf: url))
        var room = Room()
        _ = room.take(post, from: 4242, at: now - 1000)
        return room
    }()

    /// Asked from a Bash tool of agent 6: the shell, then Claude Code, then the terminal's login shell.
    static func ask(_ agent: String?) -> String {
        room.text(for: [9001, 4242, 812, 1], agent: agent, width: nil, at: now, zone: utc)
    }

    static let list = """
        room · qotafolio-c6 · 14:32:05 · 10 agents: 8 at work, 1 finished, 1 failed
        lead · fable-5-2 xhigh · 18% · waiting on 3 of its agents · 4m11s
          1 Reader: the Room as built · opus-5-5 high · 21% · running Bash "Run the live room command for this session" · 3s
          2 Builder: the hub · opus-5-5 high · 34% · waiting on 2 of its agents · 1m35s
            3 Probe the socket path length · sonnet-5-5 medium · 6% · thinking · 12s
            4 Write the hub's tests · sonnet-5-5 medium · 10% · waiting on its agent · 40s
              5 Look up LOCAL_PEERPID · haiku-5 low · 2% · running WebFetch "https://developer.apple.com/documentation/xnu" · 6s
          6 Builder: the mod · opus-5-5 high · 46% · writing "The mod reads the list each second, and posts only the agents that changed." · 4s
            7 Record a stand-in session · sonnet-5-5 medium · 13% · running Bash "Run tools/standin with three levels of agents" and 1 more · 1m11s
            8 Run the canary on 2.1.341 · sonnet-5-5 medium · 8% · failed 2m ago: "API Error: 529 overloaded"
            10 Count the bytes of a request · sonnet-5-5 medium · 4% · waiting for the model · 2s
          9 Review the plan's P11 section · opus-5-5 high · 15% · finished 2m ago: "The section names three tools that no person asked for."

        """

    @Test("room lists every agent under the agent that launched it, numbered in launch order")
    func room() {
        #expect(Self.ask(nil) == Self.list)
    }

    @Test("room 6 gives an agent at work: who launched it, its agents, its lines and what it is writing")
    func atWork() {
        #expect(Self.ask("6") == """
            6 Builder: the mod · opus-5-5 high · 46% · writing · 4s
            launched by lead at 14:21:40 · its agents: 7, 8 (failed), 10
            14:22:40  Grep "agent.list" → 4 files
            14:23:02  Bash "Run the plugin rule" → exit 0 · 14 lines · 1s
            14:23:20  launched 7 "Record a stand-in session"
            14:24:05  Write plugin/mod/room.ts → new · 212 lines
            14:24:40  Edit plugin/mod/register.ts → +12 −1
            14:25:02  Bash "Run the plugin rule" → exit 1 · 9 lines · failed · 1s
            14:25:20  The rule still counts three hooks, so it fails on the new ones. I widen it to the six the Room needs and say why in its head.
            14:25:44  Edit checks/plugin.test.mjs → +9 −4
            14:26:01  Bash "Run the plugin rule" → exit 0 · 16 lines · 1s
            14:26:30  launched 8 "Run the canary on 2.1.341"
            14:28:10  from lead: Keep the 1 KB tail; the cards need it.
            14:29:12  8 failed: API Error: 529 overloaded
            14:30:50  launched 10 "Count the bytes of a request"
            14:32:01  writing: The mod reads the list each second, and posts only the agents that changed. So a quiet session sends nothing at all and

            """)
    }

    @Test("room 9 gives a finished agent's whole answer")
    func finished() {
        #expect(Self.ask("9") == """
            9 Review the plan's P11 section · opus-5-5 high · 15% · finished at 14:30:02, after 3m12s
            launched by lead at 14:26:50
            Its answer:
            The section names three tools that no person asked for. They are tools/new fact, tools/canary and tools/replay. Decision 31 already cut the first. The canary has one user, the lead, and a run of the plugin's tests on the pinned build does its job. The replay serves the Deck page, so it moves to P14.

            """)
    }

    @Test("An agent is named by its name or description too, whole or in part, in any case")
    func byName() {
        #expect(Self.ask("review the plan's p11 section") == Self.ask("9"))
        #expect(Self.ask("canary").hasPrefix("8 Run the canary on 2.1.341 · sonnet-5-5 medium · 8% · failed at 14:29:12, after 2m42s\n"))
        #expect(Self.ask("lead") == """
            lead · fable-5-2 xhigh · 18% · waiting on 3 of its agents · 4m11s
            started at 14:00:00 · its agents: 1, 2, 6, 9 (finished)
            14:21:40  launched 6 "Builder: the mod"

            """)
    }

    @Test("A failed agent gives its lines and why it failed")
    func failed() {
        #expect(Self.ask("8") == """
            8 Run the canary on 2.1.341 · sonnet-5-5 medium · 8% · failed at 14:29:12, after 2m42s
            launched by 6 at 14:26:30
            Why it failed: API Error: 529 overloaded

            """)
    }

    @Test("A name two agents hold gives both rows, so the next call names one by its number")
    func twoMatch() {
        #expect(Self.ask("builder") == """
            room: 2 agents match "builder". Name one by its number:
              2 Builder: the hub · opus-5-5 high · 34% · waiting on 2 of its agents · 1m35s
              6 Builder: the mod · opus-5-5 high · 46% · writing "The mod reads the list each second, and posts only the agents that changed." · 4s

            """)
    }

    @Test("A name or a number no agent holds gives the whole room, so the next call names one")
    func noneMatch() {
        #expect(Self.ask("the moon") == "room: no agent here matches \"the moon\". Name one by its number:\n" + Self.list)
        #expect(Self.ask("11") == "room: no agent here matches \"11\". Name one by its number:\n" + Self.list)
    }

    @Test("At a terminal each line is cut to its width")
    func width() {
        let text = Self.room.text(for: [4242], agent: nil, width: 60, at: Self.now, zone: Self.utc)
        #expect(text.split(separator: "\n").prefix(4).joined(separator: "\n") == """
            room · qotafolio-c6 · 14:32:05 · 10 agents: 8 at work, 1 fi…
            lead · fable-5-2 xhigh · 18% · waiting on 3 of its agents ·…
              1 Reader: the Room as built · opus-5-5 high · 21% · runni…
              2 Builder: the hub · opus-5-5 high · 34% · waiting on 2 o…
            """)
    }

    @Test("The clock is the asker's zone")
    func zone() {
        let york = Self.room.text(for: [4242], agent: "9", width: nil, at: Self.now, zone: TimeZone(identifier: "America/New_York")!)
        #expect(york.hasPrefix("9 Review the plan's P11 section · opus-5-5 high · 15% · finished at 09:30:02, after 3m12s\nlaunched by lead at 09:26:50\n"))
    }
}
