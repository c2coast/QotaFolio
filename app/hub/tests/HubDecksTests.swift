import Foundation
@testable import Hub
import Kit
import Testing

/// The hub tells its host of every change of the Room, with the newest deck of every session. Each expected deck is
/// written out by hand from the posts: `HubTests.twoAgents` is a main loop and one agent of its own, `a1`.
@Suite("The hub's decks")
struct HubDecksTests {
    /// `HubTests.twoAgents`, with the pane's focus said.
    static func twoAgents(focus: String) -> String {
        HubTests.twoAgents.replacingOccurrences(of: #""cwd": "/tmp/hub-test"}"#, with: #""cwd": "/tmp/hub-test", "focus": "\#(focus)"}"#)
    }

    /// Each value told, as session, focus and the cards' keys.
    static func shown(_ told: Told<[Deck]>) -> [[String]] {
        told.all.map { $0.map { "\($0.session) \($0.focus) \($0.cards.cards.map(\.key).joined(separator: ","))" } }
    }

    @Test("A post tells the host its session's deck and focus, the same post again tells nothing, and a new focus tells it")
    func posts() async throws {
        let told = Told<[Deck]>()
        try await withHub(at: HubTests.now, changed: { told.add($0) }) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(Self.twoAgents(focus: "focused")))
            poster.send(Caller.post(Self.twoAgents(focus: "focused")))
            poster.send(Caller.post(Self.twoAgents(focus: "blurred")))
            #expect(poster.answers(3).count == 3)
        }
        #expect(Self.shown(told) == [
            ["hub-test-1 focused hub-test-1/a1"],
            ["hub-test-1 blurred hub-test-1/a1"],
            [],
        ])
        #expect(told.all.first?.first?.cards.cards.map(\.name) == ["Probe the socket"])
    }

    @Test("A process posts and ends, and the host is told within a second that its session has no deck")
    func seatEnds() async throws {
        let told = Told<[Deck]>()
        try await withHub(at: HubTests.now, changed: { told.add($0) }) { _, socket in
            let child = Process()
            child.executableURL = URL(filePath: "/usr/bin/nc")
            child.arguments = ["-U", socket.path]
            let input = Pipe()
            child.standardInput = input
            child.standardOutput = FileHandle.nullDevice
            try child.run()
            input.fileHandleForWriting.write(Data(Caller.post(HubTests.session("child-1", named: "child")).utf8))
            #expect(try await within { Self.shown(told) == [["child-1 unknown "]] })
            await end(child)
            #expect(try await within { Self.shown(told) == [["child-1 unknown "], []] })
        }
    }

    /// One caller is one process, so its second session replaces its first, as a `/clear` does.
    @Test("A new session in a process takes the old one's deck away, and the hub's stop tells the host that no session has one")
    func stop() async throws {
        let told = Told<[Deck]>()
        try await withHub(at: HubTests.now, changed: { told.add($0) }) { hub, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(HubTests.session("s1", named: "one")) + Caller.post(HubTests.session("s2", named: "two")))
            #expect(poster.answers(2).count == 2)
            await hub.stop()
            #expect(Self.shown(told) == [["s1 unknown "], ["s2 unknown "], []])
        }
        #expect(told.all.count == 3, "a second stop tells nothing")
    }

    /// The agent ended ten minutes less 300 ms before the hub's clock starts, and the clock runs with the Mac's.
    @Test("An ended agent leaves ten minutes after it ended, and the host is told with no post")
    func agentLeaves() async throws {
        let told = Told<[Deck]>()
        let ended = HubTests.now - 600_000 + 300
        let post = """
            {"session": {"id": "s1"}, "agents": [
             {"id": "a1", "kind": "subagent", "parent": "main", "description": "Finish early", "status": "finished",
              "startedAt": \(ended - 5_000), "endedAt": \(ended)}]}
            """
        try await withHub(at: HubTests.now, running: true, changed: { told.add($0) }) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(post))
            #expect(poster.answers(1).count == 1)
            #expect(Self.shown(told) == [["s1 unknown s1/a1"]])
            let posted = ContinuousClock.now
            let left = try await within { Self.shown(told) == [["s1 unknown s1/a1"], ["s1 unknown "]] }
            #expect(left, "\(Self.shown(told))")
            // The timer is set for 300 ms from the post. A timer set for another moment, or none, misses by minutes;
            // a busy Mac fires a timer late by milliseconds, so one second is right.
            #expect(posted.duration(to: .now) < .seconds(1))
        }
    }
}
