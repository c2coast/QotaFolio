import Foundation
@testable import Hub
import Kit
import Testing

/// A teammate in a pane of its own posts from its own process, and the hub reads from that process's command line
/// which room it belongs to. Measured with `tools/standin team` on Claude Code 2.1.332 and 2.1.341 on 11 December 2026:
/// the lead launches leafmate, the person runs /clear, and the lead launches latemate. Claude Code gives the lead a new
/// session id at the /clear and starts latemate with it, while the mod, which Claude Code tells of no new session at a
/// /clear, goes on posting the id from before it. Both panes carry the same `--team-name`, and each `--agent-id` is the
/// id the lead's post gives that teammate. The command lines are those the stand-in's it2 recorded, with the ids made up.
/// The clock starts at 14:00:00 UTC on 10 December 2026.
@Suite("A teammate's pane in its lead's room")
struct PaneJoinTests {
    static let t0: Int64 = 1_796_911_200_000
    static func at(_ minute: Int, _ second: Int = 0) -> Int64 { t0 + Int64(minute * 60 + second) * 1000 }
    static let utc = TimeZone(identifier: "UTC")!
    static let (lead, leafmate, latemate): (Int32, Int32, Int32) = (100, 200, 300)

    /// A teammate's command line, as Claude Code starts it in a pane: its lead's session id is the one the lead had
    /// when it launched the teammate.
    static func pane(_ name: String, lead: String) -> [String] {
        ["/opt/claude/2.1.341", "--agent-id", "\(name)@session-1a2b3c4d", "--agent-name", name, "--team-name", "session-1a2b3c4d",
         "--agent-color", "blue", "--parent-session-id", lead, "--agent-type", "general-purpose", "--model", "haiku"]
    }

    /// The hub's work on one post: the session filled from the posting process's command line, then the Room.
    static func take(_ room: inout Room, _ json: String, from pid: Int32, arguments: [String], at now: Int64) {
        var post = try! JSONDecoder().decode(SessionPost.self, from: Data(json.utf8))
        post.session = ClaudeFlags(arguments).fill(post.session)
        _ = room.take(post, from: pid, at: now)
    }

    /// The lead's row for a teammate, as Claude Code's list gives it: no model and no context, which only the pane knows.
    static func entry(_ name: String, started: Int64) -> String {
        #"{"id": "\#(name)@session-1a2b3c4d", "kind": "pane", "parent": "main", "name": "\#(name)", "status": "running", "doing": {"phase": "idle", "since": \#(started)}, "startedAt": \#(started)}"#
    }

    /// A pane's own post: its main loop with the model its requests carried.
    static func own(since: Int64) -> String {
        #"""
        {"session": {"id": "pane-\#(since)", "name": null, "cwd": "/work"}, "agents": [{"id": "main", "kind": "main",
         "model": "claude-haiku-5-5", "effort": "high", "context": {"tokens": 20000, "window": 200000}, "status": "running",
         "doing": {"phase": "thinking", "since": \#(since)}, "startedAt": \#(since)}]}
        """#
    }

    @Test("A pane launched after its lead's /clear fills its lead's entry, as one launched before it does, whoever asks")
    func afterClear() {
        var room = Room()
        let main = #"{"id": "main", "kind": "main", "model": "claude-opus-5-5", "effort": "high", "context": {"tokens": 100000, "window": 1000000}, "status": "running", "doing": {"phase": "waiting", "since": \#(Self.at(1))}, "startedAt": \#(Self.t0)}"#
        let leadPost = #"{"session": {"id": "1a2b3c4d-first", "name": "alpha", "cwd": "/work"}, "agents": [\#(main), \#(Self.entry("leafmate", started: Self.at(1))), \#(Self.entry("latemate", started: Self.at(3)))]}"#
        Self.take(&room, leadPost, from: Self.lead, arguments: ["/opt/claude/2.1.341"], at: Self.at(3))
        Self.take(&room, Self.own(since: Self.at(4, 50)), from: Self.leafmate, arguments: Self.pane("leafmate", lead: "1a2b3c4d-first"), at: Self.at(4, 50))
        Self.take(&room, Self.own(since: Self.at(4, 55)), from: Self.latemate, arguments: Self.pane("latemate", lead: "9e8f7a6b-after"), at: Self.at(4, 55))
        let list = """
            room · alpha · 14:05:00 · 2 agents: 2 at work
            lead · opus-5-5 high · 10% · waiting on 2 of its agents · 4m00s
              1 leafmate · haiku-5-5 high · 10% · thinking · 10s
              2 latemate · haiku-5-5 high · 10% · thinking · 5s

            """
        #expect(room.text(for: [Self.lead], agent: nil, width: nil, at: Self.at(5), zone: Self.utc) == list)
        #expect(room.text(for: [Self.latemate], agent: nil, width: nil, at: Self.at(5), zone: Self.utc) == list)
    }
}
