import Foundation
import Kit
import Testing

/// Who asks for an estimate, by the caller's process: 7 is the lead's, 8 a teammate's in a pane of its own, and 9 is of nobody that has posted.
@Suite("Who asks")
struct AskingLoopTests {
    static let week = "2026-12-13T10:00:00Z"

    static func post(_ session: String, _ agents: String) -> SessionPost {
        try! JSONDecoder().decode(SessionPost.self, from: Data(#"{"session": {\#(session), "limits": [{"kind": "seven_day", "resetsAt": "\#(week)"}]}, "agents": [\#(agents)]}"#.utf8))
    }

    static func main(_ model: String, _ tokens: Int?) -> String {
        #"{"id": "main", "kind": "main", "model": "\#(model)", "effort": "high", "context": {"tokens": \#(tokens.map(String.init) ?? "null"), "window": 1000000}, "status": "running", "startedAt": \#(Hand.t0)}"#
    }

    static let pane = #"{"id": "mate@team", "kind": "pane", "model": "claude-opus-5-6", "effort": "max", "status": "running", "startedAt": \#(Hand.t0)}"#

    static func room() -> Room {
        var room = Room(), mate = post(#""id": "s2", "conversation": "c2""#, main("claude-sonnet-5-6", 30_000))
        mate.session.teammate = "mate@team"
        _ = room.take(post(#""id": "s1", "conversation": "c1""#, main("claude-opus-5-6", 200_000) + "," + Hand.agent("a1") + "," + pane), from: 7, at: Hand.at(10))
        _ = room.take(mate, from: 8, at: Hand.at(11))
        return room
    }

    static let weekly = SessionWeek.resets(ResetTime(SessionWeek.time(week)!))

    @Test func `a main loop is its conversation, with its model, effort and context, also for a process beneath its own`() throws {
        let lead = AskingLoop(loop: "c1", session: CallingSession(model: "claude-opus-5-6", effort: .high, context: 200_000), week: Self.weekly)
        #expect(try Self.room().asker(for: [7], agent: nil) == lead)
        #expect(try Self.room().asker(for: [31, 30, 7, 2], agent: nil) == lead)
        #expect(try Self.room().asker(for: [7], agent: "main") == lead)
    }

    @Test func `an agent of the session is asked for by its id`() throws {
        #expect(try Self.room().asker(for: [7], agent: "a1") == AskingLoop(loop: "a1", session: CallingSession(model: "claude-sonnet-5-5", effort: .low, context: 10_000), week: Self.weekly))
        // An agent that it does not have, one of another session, and a teammate in a pane, whose loop is not known by the id of its team.
        for agent in ["a9", "mate@team"] { #expect(throws: AskingLoop.Unknown(agent: agent)) { try Self.room().asker(for: [7], agent: agent) } }
        #expect(throws: AskingLoop.Unknown(agent: "a1")) { try Self.room().asker(for: [8], agent: "a1") }
        #expect(AskingLoop.Unknown(agent: "a9").description.hasPrefix(#"The request: agent is "a9", and this session's list has no such agent."#))
    }

    @Test func `a teammate in a pane of its own is a loop by its own conversation`() throws {
        #expect(try Self.room().asker(for: [8, 7], agent: nil) == AskingLoop(loop: "c2", session: CallingSession(model: "claude-sonnet-5-6", effort: .high, context: 30_000), week: Self.weekly))
    }

    @Test func `nobody asks from no session, nor from one whose conversation the plugin has not said`() throws {
        #expect(try Self.room().asker(for: [9, 2], agent: nil) == nil)
        #expect(try Self.room().asker(for: [9, 2], agent: "a1") == nil)
        var room = Room()
        _ = room.take(Self.post(#""id": "s3""#, Self.main("claude-opus-5-6", 200_000)), from: 7, at: Hand.at(10))
        #expect(try room.asker(for: [7], agent: nil) == nil)
    }

    @Test func `a loop whose context has not been heard is known all the same`() throws {
        var room = Room()
        _ = room.take(Self.post(#""id": "s1", "conversation": "c1""#, Self.main("claude-opus-5-6", nil)), from: 7, at: Hand.at(10))
        #expect(try room.asker(for: [7], agent: nil) == AskingLoop(loop: "c1", session: nil, week: Self.weekly))
    }
}
