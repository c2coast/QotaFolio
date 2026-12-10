import Darwin
import Foundation
@testable import Hub
import Testing

/// The hub on a real socket in a temporary folder, asked at 14:32:05 UTC on 10 December 2026. Every text
/// below is written out by hand from the post.
@Suite("The hub")
struct HubTests {
    static let now: Int64 = 1_796_913_125_000
    static let empty = "room: no Claude Code session is in the Room.\n"

    /// The main loop thinking for 12 s, and one agent of its own running Bash for 3 s.
    static let twoAgents = """
        {"session": {"id": "hub-test-1", "name": "hub-test", "cwd": "/tmp/hub-test"},
         "agents": [
          {"id": "main", "kind": "main", "parent": null, "model": "claude-opus-5-5", "effort": "high",
           "context": {"tokens": 212000, "window": 1000000}, "status": "running",
           "doing": {"phase": "thinking", "since": \(now - 12_000)}, "startedAt": \(now - 60_000), "endedAt": null},
          {"id": "a1", "kind": "subagent", "parent": "main", "description": "Probe the socket",
           "model": "claude-sonnet-5-5", "effort": "medium", "context": {"tokens": 12000, "window": 200000},
           "status": "running", "startedAt": \(now - 30_000),
           "doing": {"phase": "tool", "since": \(now - 3_000), "tool": {"name": "Bash", "caption": "Count the bytes", "others": 0}}}
         ]}
        """

    static func session(_ id: String, named name: String) -> String {
        #"{"session": {"id": "\#(id)", "name": "\#(name)"}, "agents": []}"#
    }

    @Test("One caller posts, another asks, and the answer is the Room's text for that post")
    func postThenAsk() async throws {
        try await withHub(at: Self.now) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(Self.twoAgents))
            #expect(poster.answers(1) == [.answer(status: 200, text: #"{"seat":"new"}"#)])
            #expect(Hub.askRoom(socket) == .answer(status: 200, text: """
                room · hub-test · 14:32:05 · 1 agent: 1 at work
                lead · opus-5-5 high · 21% · thinking · 12s
                  1 Probe the socket · sonnet-5-5 medium · 6% · running Bash "Count the bytes" · 3s

                """))
            #expect(Hub.askRoom(socket, agent: "Probe the socket", width: 120) == .answer(status: 200, text: """
                1 Probe the socket · sonnet-5-5 medium · 6% · running Bash "Count the bytes" · 3s
                launched by lead at 14:31:35

                """))
        }
    }

    @Test("Two posts in one write are both answered: the first finds no seat, the second finds one")
    func twoPostsInOneWrite() async throws {
        try await withHub(at: Self.now) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(Self.session("s1", named: "one")) + Caller.post(Self.session("s1", named: "one")))
            #expect(poster.answers(2) == [.answer(status: 200, text: #"{"seat":"new"}"#), .answer(status: 200, text: "{}")])
        }
    }

    @Test("A post that does not read as a session gets 400, and the connection goes on")
    func undecodablePost() async throws {
        try await withHub(at: Self.now) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(#"{"session": {"name": "no id"}, "agents": []}"#) + Caller.post(Self.session("s1", named: "one")))
            let heard = poster.answers(2)
            #expect(heard.count == 2)
            guard case .answer(400, let reason)? = heard.first else {
                Issue.record("heard \(heard)")
                return
            }
            #expect(reason.hasPrefix("The post does not read as a session: at session, "))
            #expect(heard.last == .answer(status: 200, text: #"{"seat":"new"}"#))
        }
    }

    @Test("A request in another version gets 410, an unknown question 404, and a chunked body 400 and the end of the connection")
    func refusals() async throws {
        try await withHub(at: Self.now) { _, socket in
            #expect(Hub.ask(socket, "GET /v2/room", within: .seconds(3)) == .answer(status: 410, text: "QotaFolio reads protocol 1.\n"))
            #expect(Hub.ask(socket, "GET /v1/doctor", within: .seconds(3)) == .answer(status: 404, text: "QotaFolio has no question GET /v1/doctor.\n"))
            let chunked = Caller(socket)
            chunked.send("POST /v1/session HTTP/1.1\r\ntransfer-encoding: chunked\r\n\r\n2\r\n{}\r\n0\r\n\r\n")
            #expect(chunked.answers(2) == [
                .answer(status: 400, text: "QotaFolio reads HTTP/1.1 with each body sized by Content-Length.\n"), .notRunning,
            ])
        }
    }

    @Test("A process posts and ends, and its seat leaves within a second")
    func seatLeavesWithItsProcess() async throws {
        try await withHub(at: Self.now) { _, socket in
            let child = Process()
            child.executableURL = URL(filePath: "/usr/bin/nc")
            child.arguments = ["-U", socket.path]
            let input = Pipe()
            child.standardInput = input
            child.standardOutput = FileHandle.nullDevice
            try child.run()
            input.fileHandleForWriting.write(Data(Caller.post(Self.session("child-1", named: "child")).utf8))
            #expect(try await within(.seconds(2)) { Hub.askRoom(socket).text.hasPrefix("room · child · ") })
            child.terminate()
            child.waitUntilExit()
            let ended = ContinuousClock.now
            #expect(try await within(.seconds(1)) { Hub.askRoom(socket).text == Self.empty })
            #expect(ended.duration(to: .now) < .seconds(1))
        }
    }

    /// macOS refuses SO_NOSIGPIPE on an accepted socket whose caller has gone. A write to it then ends the
    /// whole process with SIGPIPE, so this test would end the test run.
    @Test("A caller that closes before the hub accepts it leaves the hub answering")
    func callerGoneBeforeAccept() async throws {
        try await withHub(at: Self.now) { hub, socket in
            let held = DispatchSemaphore(value: 0)
            await withCheckedContinuation { entered in
                hub.queue.async {
                    entered.resume()
                    held.wait()
                }
            }
            do {
                let gone = Caller(socket)
                gone.send("GET /v1/room HTTP/1.1\r\nhost: qotafolio\r\n\r\n")
            }
            held.signal()
            #expect(Hub.askRoom(socket) == .answer(status: 200, text: Self.empty))
        }
    }

    @Test("The hub refuses a socket's path over 103 bytes, and removes the socket's file when it stops")
    func theSocketsFile() async throws {
        let long = URL(filePath: "/tmp/" + String(repeating: "p", count: 99))
        await #expect(throws: HubError.tooLong(path: long.path, bytes: 104)) { try await Hub(socket: long).start() }
        try await withHub(at: Self.now) { hub, socket in
            #expect(FileManager.default.fileExists(atPath: socket.path))
            await hub.stop()
            #expect(!FileManager.default.fileExists(atPath: socket.path))
        }
    }

    /// In a folder that does not exist, bind fails with ENOENT, and the calls after it would fail with errors of their own.
    @Test("A hub that cannot bind says that bind failed, and why")
    func bindFails() async {
        let socket = URL(filePath: NSTemporaryDirectory()).appending(path: "no-folder-\(getpid())/h.sock")
        await #expect(throws: HubError.failed(call: "bind", errno: ENOENT)) { try await Hub(socket: socket).start() }
    }

    @Test("A question to a socket nobody listens on hears that the app is not running")
    func notRunning() {
        #expect(Hub.askRoom(URL(filePath: NSTemporaryDirectory()).appending(path: "no-hub-\(getpid()).sock")) == .notRunning)
    }
}
