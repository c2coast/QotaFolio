import Foundation
import Kit
import Testing

/// The one place where the mod and Kit meet on real bytes. `recordings/room/three-levels/posts.jsonl` holds the
/// 46 posts the mod sent from a stand-in session on Claude Code 2.1.341 to the app's real hub, in order, each as
/// `{"at": <ms the hub got it>, "pid": 1000, "want": [<ids whose lines it carries>], "body": <the post>,
/// "answer": <the hub's answer>}`. The mod's own test, `checks/room.test.mjs`, makes the same stream. A field renamed
/// on either side fails here.
///
/// The stand-in's script, `QF-ROOM` in `tools/standin-model.py`: the main loop (opus-5-5, medium) launches a chain
/// three levels deep, "chain level one" (its own dials), "chain level two" (sonnet, low) and "chain level three"
/// (haiku, its parent's low), whose leaf streams eight lines and runs one Bash call of a second. Then it launches
/// three at once: "fan quick leaf" (haiku, high), which does what the leaf did; "fan slow sleeper" (sonnet, the
/// session's medium), which sleeps three seconds; and "fan failing one", whose request the stand-in refuses, so it
/// never has an effort. Every text below is written out by hand from that script, the times in the posts, and the
/// Room's words, asked in UTC on 11 December 2026. The session has no name, so the room is named after the last
/// folder of its `cwd`, `work`. Every context is about 1% of a window of a million tokens, but the failing one's,
/// which no request measured.
@Suite("The mod's recorded posts, read by Kit")
struct RoomContractTests {
    struct Recorded: Decodable {
        var at: Int64
        var pid: Int32
        var body: SessionPost
        /// The hub's answer to the post when it was recorded.
        var answer: Answer?

        struct Answer: Decodable, Equatable {
            var want: [String]
            var older: Bool?
            var work: Bool?
        }
    }

    /// The posts of a recording of `recordings/room/`, in order. A post that does not decode fails the test with its
    /// line and its path in the post.
    static func recorded(_ name: String = "three-levels") throws -> [Recorded] {
        let url = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "recordings/room/\(name)/posts.jsonl")
        return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").enumerated().map { index, line in
            do {
                return try JSONDecoder().decode(Recorded.self, from: Data(line.utf8))
            } catch {
                Issue.record("posts.jsonl:\(index + 1) does not decode: \(error)")
                throw error
            }
        }
    }

    static let utc = TimeZone(identifier: "UTC")!
    /// Asked from a shell that Claude Code, pid 1000, started.
    static let asker: [Int32] = [4242, 1000]

    /// The hub that recorded the posts ran Kit's Room, so each answer it gave is held from the other side: replayed in
    /// order from an empty Room, each post wants the lines the recorded answer wanted.
    @Test("Every recorded post decodes, and Kit wants the lines the hub's recorded answer wanted", arguments: [
        "three-levels", "limits", "cards-3", "cards-5", "cards-8", "cards-10", "cards-20", "families", "work",
    ])
    func answers(_ name: String) throws {
        let posts = try Self.recorded(name)
        var room = Room()
        for (n, post) in posts.enumerated() {
            let taken = room.take(post.body, from: post.pid, at: post.at)
            let answer = try #require(post.answer, "post \(n) of \(name) has no answer")
            #expect(Recorded.Answer(want: taken.want, older: taken.older ? true : nil, work: taken.work ? true : nil) == answer, "post \(n) of \(name)")
        }
    }

    @Test("The room reads as the script ran: three levels at work, then every agent ended and the lead idle")
    func replay() throws {
        let posts = try Self.recorded()
        #expect(posts.count == 46)
        var room = Room()
        func take(_ posts: ArraySlice<Recorded>) {
            for post in posts { _ = room.take(post.body, from: post.pid, at: post.at) }
        }

        // The 18th post, at 14:09:43.317, is the last while the leaf runs its Bash call, which began at 14:09:42.310.
        // Each agent above it waits on it: the lead since 14:09:36.744, level one since .752 and level two since .758.
        // The leaf's lines came to the app with the 13th post: its brief, and the eight lines it streamed.
        take(posts[..<18])
        let deep = posts[17].at
        #expect(room.text(for: Self.asker, agent: nil, width: nil, at: deep, zone: Self.utc) == """
            room · work · 14:09:43 · 3 agents: 3 at work
            lead · opus-5-5 medium · 1% · waiting on its agent · 6s
              1 chain level one · opus-5-5 medium · 1% · waiting on its agent · 6s
                2 chain level two · sonnet-5-5 low · 1% · waiting on its agent · 6s
                  3 chain level three · haiku-5-5 low · 1% · running Bash "leaf echo after a second" · 1s

            """)
        #expect(room.text(for: Self.asker, agent: "3", width: nil, at: deep, zone: Self.utc) == """
            3 chain level three · haiku-5-5 low · 1% · running Bash "leaf echo after a second" · 1s
            launched by 2 at 14:09:36
            14:09:36  from 2: QF-DEPTH 0
            14:09:37  Leaf line 0. Leaf line 1. Leaf line 2. Leaf line 3. Leaf line 4. Leaf line 5. Leaf line 6. Leaf line 7.

            """)

        // After the last post every agent has ended but the main loop, idle since 14:09:49.950, so the room lists
        // none. Asked at 14:09:51. The fan took numbers 4, 5 and 6 in launch order. The last post carries the main
        // loop's twelfth line, its final answer.
        take(posts[18...])
        let end: Int64 = 1_796_998_191_000
        #expect(room.text(for: Self.asker, agent: nil, width: nil, at: end, zone: Self.utc) == """
            room · work · 14:09:51 · no agents
            lead · opus-5-5 medium · 1% · idle · 1s

            """)
        #expect(room.text(for: Self.asker, agent: "lead", width: nil, at: end, zone: Self.utc) == """
            lead · opus-5-5 medium · 1% · idle · 1s
            started at 14:09:36
            14:09:36  from user: QF-ROOM
            14:09:36  Main launches a chain three levels deep.
            14:09:36  launched 1 "chain level one"
            14:09:43  1 finished: LEVEL-1-FINAL child said:
            14:09:43  Main launches three at once.
            14:09:43  launched 4 "fan quick leaf"
            14:09:43  launched 5 "fan slow sleeper"
            14:09:43  launched 6 "fan failing one"
            14:09:43  6 failed: API Error: 400 QF stand-in refuses this request on purpose
            14:09:46  5 finished: SLOW-FINAL slept.
            14:09:49  4 finished: LEAF-FINAL-ANSWER the leaf finished its tool call.
            14:09:49  ROOM-FINAL main is done.

            """)
    }

    /// `recordings/room/limits/` holds the stand-in session `tools/standin six --limits 1797156000`, on Claude Code
    /// 2.1.341: two posts. Claude Code tells the mod the limits at the session's start, so each post carries the
    /// stand-in's one window, the week, which resets 1,797,156,000 seconds after 1970: 10:00:00 UTC on Sunday
    /// 13 December 2026. The mod's own test, `checks/room-limits.test.mjs`, makes the same posts.
    @Test("A session's posts with its limits decode, and say the stand-in's week from the first post on")
    func limits() throws {
        let posts = try Self.recorded("limits")
        let stand = Date(timeIntervalSince1970: 1_797_156_000)
        let said = [LimitSaid(kind: "seven_day", resetsAt: stand)]
        #expect(posts.map(\.body.session.limits) == [said, said])
        let week = SessionWeek.resets(ResetTime(stand))
        var room = Room()
        var weeks: [SessionWeek] = []
        for post in posts {
            _ = room.take(post.body, from: post.pid, at: post.at)
            weeks.append(room.week(of: post.pid))
        }
        #expect(weeks == [week, week])
    }

    /// What the script of a cast says of a turn, and not the ids, the times and the tokens of input that a real session gives it.
    struct Told: Equatable {
        var kind: Run.Kind, opened: Run.Opened, model: String, effort: String
        var requests: Int, output: Int
        var answer: Int?, lead: [Int]?, brief: Int?, type: String?, background: Bool?

        init(_ kind: Run.Kind, _ opened: Run.Opened, _ model: String, _ effort: String, requests: Int, output: Int, answer: Int? = nil,
             lead: [Int]? = nil, brief: Int? = nil, type: String? = nil, background: Bool? = nil) {
            (self.kind, self.opened, self.model, self.effort, self.requests, self.output) = (kind, opened, model, effort, requests, output)
            (self.answer, self.lead, self.brief, self.type, self.background) = (answer, lead, brief, type, background)
        }

        init(_ run: Run) {
            self.init(run.kind, run.opened ?? .unknown, run.model, run.effort ?? "none", requests: run.requests, output: run.tokens.output, answer: run.answerChars,
                      lead: run.parentAtStart.flatMap { start in run.parentAtEnd.map { [start, $0] } }, brief: run.briefChars, type: run.type, background: run.background)
        }
    }

    /// `recordings/room/work/` holds two sessions side by side, as they stand for days after an update. The session of process
    /// 1000 has a copy of the mod that says no work: its two posts are those of `recordings/room/limits/`. The session of
    /// process 2000 is the cast `tools/standin-casts/work.py`, on Claude Code 2.1.358 with the mod that says its turns.
    ///
    /// The script gives each value here. The stand-in says 20 tokens of output for each request, and no cache. The main loop
    /// makes five requests in the turn that the person's prompt opens: it launches the reader and the timer in its first,
    /// writes to the reader in its second, waits in its third, launches the workflow in its fourth and answers in its fifth.
    /// So each launch finds that it has begun one, the message two, and the reader's second turn ends while it waits, in its
    /// third. The workflow's agents begin and end once it has begun all five, and their notice opens its second turn. The
    /// prompts are 45, 21, 35 and 33 long, and the answers 37, 25, 32, 35 and 32.
    @Test("Of two sessions side by side, one whose mod says work and one whose does not, the runs are the first one's alone")
    func besideAnOlderMod() throws {
        let posts = try Self.recorded("work")
        #expect(try posts.filter { $0.pid == 1000 }.map(\.answer) == Self.recorded("limits").map(\.answer))
        var room = Room()
        var runs: [String: Run] = [:]
        for post in posts {
            let said = room.take(post.body, from: post.pid, at: post.at).spent?.runs ?? []
            #expect(post.pid == 2000 || said.isEmpty)
            for run in said { runs[run.turn] = run }
        }
        let opus = "claude-opus-5-6", haiku = "claude-haiku-5-5", agent = "general-purpose", flow = "workflow-subagent"
        #expect(runs.mapValues(Told.init) == [
            "turn-1": Told(.main, .person, opus, "medium", requests: 5, output: 100),
            "turn-2": Told(.subagent, .launch, haiku, "low", requests: 2, output: 40, answer: 37, lead: [1, 1], brief: 45, type: agent, background: false),
            "turn-3": Told(.subagent, .launch, "claude-sonnet-5-6", "medium", requests: 1, output: 20, answer: 25, lead: [1, 1], brief: 21, type: agent, background: false),
            "turn-4": Told(.subagent, .message, haiku, "low", requests: 1, output: 20, answer: 32, lead: [2, 3], type: agent, background: false),
            "turn-5": Told(.workflow, .launch, opus, "medium", requests: 2, output: 40, answer: 35, lead: [5, 5], brief: 35, type: flow),
            "turn-6": Told(.workflow, .launch, opus, "medium", requests: 1, output: 20, answer: 32, lead: [5, 5], brief: 33, type: flow),
            "turn-7": Told(.main, .report, opus, "medium", requests: 1, output: 20),
        ])
        // Every turn is whole and ended, in the one conversation, and no request read or wrote a cache.
        let all = Array(runs.values)
        #expect(all.allSatisfy { $0.whole && $0.outcome == .answer && $0.conversation == "session-2" && $0.startedAt < $0.endedAt })
        #expect(all.allSatisfy { $0.tokens.read + $0.tokens.written5m + $0.tokens.written1h == 0 && $0.first > 0 })
        // A turn's one request reads what its context holds, and its two read the first and the last.
        #expect(all.filter { $0.requests < 3 }.allSatisfy { $0.tokens.input == ($0.requests == 1 ? $0.first : $0.first + $0.last) })
        // The reader's two turns are one agent's. The main loop has none above it, and launched every other. The workflow's two are of one run.
        #expect(runs["turn-2"]?.agent == runs["turn-4"]?.agent && Set(all.map(\.agent)).count == 5)
        #expect(all.allSatisfy { $0.parent == ($0.kind == .main ? nil : "session-2") && ($0.kind == .main) == ($0.agent == "session-2") })
        #expect(runs["turn-5"]?.workflow != nil && runs["turn-5"]?.workflow == runs["turn-6"]?.workflow && all.filter { $0.workflow != nil }.count == 2)
    }
}
