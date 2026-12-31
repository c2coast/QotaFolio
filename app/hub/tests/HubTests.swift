import Darwin
import Foundation
@testable import Hub
import Kit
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
            #expect(poster.answers(1) == [.answer(status: 200, text: #"{"want":[]}"#)])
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

    /// 2026-12-13T10:00:00Z is 1 797 156 000 s since 1970: 14:32:05 on 10 December is 1 796 913 125, three days
    /// on is 259 200 s more, and 14:32:05 to 10:00:00 is 4 h 32 min 5 s, 16 325 s, back.
    static let week = ResetTime(Date(timeIntervalSince1970: 1_797_156_000))

    static func limits(_ json: String) -> String {
        #"{"session": {"id": "s1", "limits": \#(json)}, "agents": []}"#
    }

    @Test("The closure is called once for each accepted post, with the week of the seat that posted, and not for a post that got 400")
    func hostIsTold() async throws {
        let told = Told<SessionWeek>()
        try await withHub(at: Self.now, posted: { told.add($0) }) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(Self.session("s1", named: "one")))
            poster.send(Caller.post(Self.limits(#"[{"kind": "five_hour", "resetsAt": "2026-12-10T16:00:00.000Z"}, {"kind": "seven_day", "resetsAt": "2026-12-13T10:00:00.000Z"}]"#)))
            poster.send(Caller.post(Self.limits(#"[{"kind": "five_hour", "resetsAt": "2026-12-10T16:00:00.000Z"}]"#)))
            poster.send(Caller.post(Self.limits(#"[{"kind": "seven_day", "resetsAt": "2101-01-01T00:00:00.000Z"}]"#)))
            poster.send(Caller.post(#"{"session": {"name": "no id"}, "agents": []}"#))
            let heard = poster.answers(5)
            #expect(heard.map { if case .answer(let status, _) = $0 { status } else { 0 } } == [200, 200, 200, 400, 400])
            #expect(told.all == [.unknown, .resets(Self.week), .noWeek])
        }
    }

    /// A post from the copy of the mod loaded at 5: the main loop; a1, whose lines changed twice and are not
    /// in the post; a2, whose start is before 1970; and a3, whose lines never changed. Then a post from an older copy,
    /// loaded at 4, and one from the same copy that says only the main loop.
    @Test("A post's answer is JSON: the agents whose lines the app wants, each row it skipped, and whether it came from an older copy")
    func postAnswers() async throws {
        let session = { (loaded: Int) in #"{"id": "s2", "name": "two", "loaded": \#(loaded)}"# }
        let main = #"{"id": "main", "kind": "main", "status": "running", "startedAt": \#(Self.now - 60_000)}"#
        let row = { (id: String, started: String, text: Int) in
            #"{"id": "\#(id)", "kind": "subagent", "parent": "main", "status": "running", "startedAt": \#(started), "text": \#(text)}"#
        }
        let first = #"{"session": \#(session(5)), "agents": [\#(main), \#(row("a1", "\(Self.now - 30_000)", 2)), \#(row("a2", "-1", 1)), \#(row("a3", "\(Self.now - 20_000)", 0))]}"#
        let why = "at agents.2.startedAt, -1.0 is not a time from 1970 to the year 2100 in milliseconds."
        let skipped = Told<SessionPost.Refused>()
        try await withHub(at: Self.now, refused: { skipped.add($0) }) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(first))
            poster.send(Caller.post(#"{"session": \#(session(4)), "agents": [\#(main)]}"#))
            poster.send(Caller.post(#"{"session": \#(session(5)), "agents": [{"kind": "subagent"}, \#(main)]}"#))
            let heard = poster.answers(3)
            #expect(heard.prefix(2) == [
                .answer(status: 200, text: #"{"refused":[{"id":"a2","why":"\#(why)"}],"want":["a1"]}"#),
                .answer(status: 200, text: #"{"older":true,"want":[]}"#),
            ])
            // The third row's why is Foundation's words for a missing key, so only its place is held here.
            #expect(heard.last?.text.hasPrefix(#"{"refused":[{"id":null,"why":"at agents.0, "#) == true)
            #expect(heard.last?.text.hasSuffix(#""}],"want":[]}"#) == true)
            #expect(skipped.all.map(\.id) == ["a2", nil])
            #expect(skipped.all.first?.why == why)
            #expect(Hub.askRoom(socket) == .answer(status: 200, text: "room · two · 14:32:05 · no agents\nlead · ? · ctx – · running\n"))
        }
    }

    /// The entry of a1 says that −1 requests were answered.
    @Test("An entry of work that does not read is told to the host with its agent and why, and the answer does not name it")
    func unreadWork() async throws {
        let skipped = Told<SessionPost.Refused>()
        try await withHub(at: Self.now, refused: { skipped.add($0) }) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(HubSpentTests.work(loaded: 5, requests: -1)))
            #expect(poster.answers(1) == [.answer(status: 200, text: #"{"want":[],"work":true}"#)])
            #expect(skipped.all == [SessionPost.Refused(id: "a1", why: "at work.0.requests, -1 is not a count from 0 to 1000000000.")])
        }
    }

    /// The first post says a1's lines changed once and carries none, so the app wants them. The second carries them.
    @Test("Two posts in one write are both answered, in order: the first wants a1's lines, the second has them")
    func twoPostsInOneWrite() async throws {
        let a1 = { (lines: String) in
            #"{"session": {"id": "s1", "name": "one"}, "agents": [{"id": "a1", "kind": "subagent", "status": "running", "startedAt": 0, "text": 1\#(lines)}]}"#
        }
        try await withHub(at: Self.now) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(a1("")) + Caller.post(a1(#", "lines": [{"t": 0, "kind": "said", "text": "Begun."}]"#)))
            #expect(poster.answers(2) == [.answer(status: 200, text: #"{"want":["a1"]}"#), .answer(status: 200, text: #"{"want":[]}"#)])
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
            #expect(heard.last == .answer(status: 200, text: #"{"want":[]}"#))
        }
    }

    /// Each number would overflow the Room's arithmetic, and so end the app, if the row were taken. The row is
    /// skipped, the post is taken without it, and its answer names the row and where it does not read.
    @Test("A row with a time or a count that cannot be true is skipped, the post is taken, and the room still answers, at any width")
    func impossibleNumbers() async throws {
        let agents = [
            #"{"id": "a1", "kind": "subagent", "status": "finished", "startedAt": 0, "endedAt": -9223372036854775808}"#,
            #"{"id": "a1", "kind": "subagent", "status": "running", "startedAt": 0, "doing": {"phase": "thinking", "since": -9223372036854775808}}"#,
            #"{"id": "a1", "kind": "subagent", "status": "running", "startedAt": 0, "lines": [{"t": 0, "kind": "ran", "ms": 1e300}]}"#,
            #"{"id": "a1", "kind": "subagent", "status": "running", "startedAt": 0, "context": {"tokens": 9223372036854775807, "window": 1}}"#,
        ]
        let skipped = Told<SessionPost.Refused>()
        try await withHub(at: Self.now, refused: { skipped.add($0) }) { _, socket in
            let poster = Caller(socket)
            for agent in agents {
                poster.send(Caller.post(#"{"session": {"id": "s1", "name": "one"}, "agents": [\#(agent)]}"#))
            }
            let heard = poster.answers(4).map(\.text)
            let places = ["endedAt", "doing.since", "lines.0.ms", "context.tokens"]
            #expect(heard.count == 4)
            for (answer, place) in zip(heard, places) {
                #expect(answer.hasPrefix(#"{"refused":[{"id":"a1","why":"at agents.0.\#(place), "#), "\(answer)")
                #expect(answer.hasSuffix(#""}],"want":[]}"#), "\(answer)")
            }
            #expect(skipped.all.map(\.id) == ["a1", "a1", "a1", "a1"])
            #expect(Hub.askRoom(socket) == .answer(status: 200, text: "room · one · 14:32:05 · no agents\nlead · ? · ctx – · unknown\n"))
            #expect(Hub.ask(socket, "GET /v1/room?width=-9223372036854775808", within: hung) == .answer(status: 200, text: "…\n…\n"))
        }
    }

    /// The plugin before 1.2.0 posts protocol 1 to `POST /v1/session`. Its post is answered 410 and the Room holds no seat for it.
    @Test("A post of protocol 1 and a request in another version get 410, an unknown question 404, and a chunked body 400 and the end of the connection")
    func refusals() async throws {
        let gone = Heard.answer(status: 410, text: "QotaFolio reads POST /v2/session and GET /v1/room.\n")
        try await withHub(at: Self.now) { _, socket in
            let old = Caller(socket)
            old.send(Caller.post(Self.twoAgents, to: "/v1/session"))
            #expect(old.answers(1) == [gone])
            #expect(Hub.askRoom(socket) == .answer(status: 200, text: Self.empty))
            #expect(Hub.ask(socket, "GET /v3/room", within: hung) == gone)
            #expect(Hub.ask(socket, "GET /v2/room", within: hung) == .answer(status: 404, text: "QotaFolio has no question GET /v2/room.\n"))
            #expect(Hub.ask(socket, "GET /v1/doctor", within: hung) == .answer(status: 404, text: "QotaFolio has no question GET /v1/doctor.\n"))
            let chunked = Caller(socket)
            chunked.send("POST /v2/session HTTP/1.1\r\ntransfer-encoding: chunked\r\n\r\n2\r\n{}\r\n0\r\n\r\n")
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
            #expect(try await within { Hub.askRoom(socket).text.hasPrefix("room · child · ") })
            await end(child)
            let ended = ContinuousClock.now
            #expect(try await within { Hub.askRoom(socket).text == Self.empty })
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
        await #expect(throws: HubError.tooLong(path: long.path, bytes: 104)) { try await Hub(socket: long, spent: { _ in }).start() }
        try await withHub(at: Self.now) { hub, socket in
            #expect(FileManager.default.fileExists(atPath: socket.path))
            await hub.stop()
            #expect(!FileManager.default.fileExists(atPath: socket.path))
        }
    }

    /// The socket takes about 8 KB of an answer at a time, so an answer of 100 KB to a slow reader is written in
    /// parts, each when the socket has room again. The answer is one agent's last twenty lines, each of 5 008 characters.
    @Test("A long answer reaches a slow reader whole, and the same connection asks again")
    func longAnswerSlowly() async throws {
        let said = (1 ... 20).map { "line \($0): " + String(repeating: "x", count: 5000) }
        let lines = said.map { #"{"t": \#(Self.now - 10_000), "kind": "said", "text": "\#($0)"}"# }
        let post = """
            {"session": {"id": "s1", "name": "one"}, "agents": [
             {"id": "a1", "kind": "subagent", "parent": "main", "description": "Write the long answer",
              "model": "claude-sonnet-5-5", "effort": "medium", "context": {"tokens": 12000, "window": 200000},
              "status": "running", "doing": {"phase": "thinking", "since": \(Self.now - 10_000)}, "startedAt": \(Self.now - 60_000),
              "lines": [\(lines.joined(separator: ","))]}]}
            """
        let expected = """
            1 Write the long answer · sonnet-5-5 medium · 6% · thinking · 10s
            launched by lead at 14:31:05
            \(said.map { "14:31:55  " + $0 }.joined(separator: "\n"))

            """
        #expect(expected.utf8.count > 100_000)
        try await withHub(at: Self.now) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(post))
            #expect(poster.answers(1) == [.answer(status: 200, text: #"{"want":[]}"#)])
            let asker = Caller(socket)
            for _ in 1 ... 2 {
                asker.send("GET /v1/room?agent=1 HTTP/1.1\r\nhost: qotafolio\r\n\r\n")
                let heard = asker.answers(1, slowly: true)
                #expect(heard == [.answer(status: 200, text: expected)], "heard \(heard.first?.text.utf8.count ?? 0) bytes")
            }
        }
    }

    /// The most the mod sends in one post, as `plugin/mod/lines.ts` bounds it: the first post after the app's restart,
    /// which carries every agent's lines. Thirty agents, each with a description of 160 characters and a hundred said
    /// lines of 400, each character one of three bytes. `clean` in `lines.ts` turns every control character into a
    /// space, so no character of a line is written in more. The post is about 3.7 MB.
    @Test("A post of the most the mod sends is taken")
    func largestPost() async throws {
        let line = #"{"t": \#(Self.now), "kind": "said", "text": "\#(String(repeating: "語", count: 400))"}"#
        let lines = Array(repeating: line, count: 100).joined(separator: ",")
        let agents = (1 ... 30).map { n in
            #"{"id": "a\#(n)", "kind": "subagent", "parent": "main", "description": "\#(String(repeating: "語", count: 160))","#
                + #" "status": "running", "startedAt": \#(Self.now - 60_000), "text": 100, "lines": [\#(lines)]}"#
        }
        let json = #"{"session": {"id": "largest", "name": "largest"}, "agents": [\#(agents.joined(separator: ","))]}"#
        #expect(json.utf8.count > 3_600_000)
        try await withHub(at: Self.now) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(json))
            #expect(poster.answers(1) == [.answer(status: 200, text: #"{"want":[]}"#)])
            #expect(Hub.askRoom(socket).text.hasPrefix("room · largest · 14:32:05 · 30 agents: 30 at work\n"))
        }
    }

    /// In a folder that does not exist, bind fails with ENOENT, and the calls after it would fail with errors of their own.
    @Test("A hub that cannot bind says that bind failed, and why")
    func bindFails() async {
        let socket = URL(filePath: NSTemporaryDirectory()).appending(path: "no-folder-\(getpid())/h.sock")
        await #expect(throws: HubError.failed(call: "bind", errno: ENOENT)) { try await Hub(socket: socket, spent: { _ in }).start() }
    }

    @Test("A question to a socket nobody listens on hears that the app is not running")
    func notRunning() {
        #expect(Hub.askRoom(URL(filePath: NSTemporaryDirectory()).appending(path: "no-hub-\(getpid()).sock")) == .notRunning)
    }
}
