import Foundation
import Kit
import Testing

/// The one place where the mod and Kit meet on real bytes. `recordings/room/three-levels/posts.jsonl` holds the
/// 49 posts the mod sent from a stand-in session on Claude Code 2.1.341 to the app's real hub, in order, each as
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
        "three-levels", "limits", "cards-3", "cards-5", "cards-8", "cards-10", "cards-20", "families",
    ])
    func answers(_ name: String) throws {
        let posts = try Self.recorded(name)
        var room = Room()
        for (n, post) in posts.enumerated() {
            let taken = room.take(post.body, from: post.pid, at: post.at)
            let answer = try #require(post.answer, "post \(n) of \(name) has no answer")
            #expect(Recorded.Answer(want: taken.want, older: taken.older ? true : nil) == answer, "post \(n) of \(name)")
        }
    }

    @Test("The room reads as the script ran: three levels at work, then every agent ended and the lead idle")
    func replay() throws {
        let posts = try Self.recorded()
        #expect(posts.count == 49)
        var room = Room()
        func take(_ posts: ArraySlice<Recorded>) {
            for post in posts { _ = room.take(post.body, from: post.pid, at: post.at) }
        }

        // The 18th post, at 13:42:35.339, is the last while the leaf runs its Bash call, which began at 13:42:34.331.
        // Each agent above it waits on it: the lead since 13:42:28.763, level one since .772 and level two since .779.
        // The leaf's lines came to the app with the 14th post: its brief, and the eight lines it streamed.
        take(posts[..<18])
        let deep = posts[17].at
        #expect(room.text(for: Self.asker, agent: nil, width: nil, at: deep, zone: Self.utc) == """
            room · work · 13:42:35 · 3 agents: 3 at work
            lead · opus-5-5 medium · 1% · waiting on its agent · 6s
              1 chain level one · opus-5-5 medium · 1% · waiting on its agent · 6s
                2 chain level two · sonnet-5-5 low · 1% · waiting on its agent · 6s
                  3 chain level three · haiku-5-5 low · 1% · running Bash "leaf echo after a second" · 1s

            """)
        #expect(room.text(for: Self.asker, agent: "3", width: nil, at: deep, zone: Self.utc) == """
            3 chain level three · haiku-5-5 low · 1% · running Bash "leaf echo after a second" · 1s
            launched by 2 at 13:42:28
            13:42:28  from 2: QF-DEPTH 0
            13:42:29  Leaf line 0. Leaf line 1. Leaf line 2. Leaf line 3. Leaf line 4. Leaf line 5. Leaf line 6. Leaf line 7.

            """)

        // After the last post every agent has ended but the main loop, idle since 13:42:41.984, so the room lists
        // none. Asked at 13:42:43. The fan took numbers 4, 5 and 6 in launch order. The last post says the main loop's
        // lines changed a twelfth time, with its final answer, "ROOM-FINAL main is done.", and the app wanted them, but
        // `claude -p` ended before the mod could post again: the app holds the eleven lines of the post before.
        take(posts[18...])
        let end: Int64 = 1_796_996_563_000
        #expect(room.text(for: Self.asker, agent: nil, width: nil, at: end, zone: Self.utc) == """
            room · work · 13:42:43 · no agents
            lead · opus-5-5 medium · 1% · idle · 1s

            """)
        #expect(room.text(for: Self.asker, agent: "lead", width: nil, at: end, zone: Self.utc) == """
            lead · opus-5-5 medium · 1% · idle · 1s
            started at 13:42:28
            13:42:28  from user: QF-ROOM
            13:42:28  Main launches a chain three levels deep.
            13:42:28  launched 1 "chain level one"
            13:42:35  1 finished: LEVEL-1-FINAL child said:
            13:42:35  Main launches three at once.
            13:42:35  launched 4 "fan quick leaf"
            13:42:35  launched 5 "fan slow sleeper"
            13:42:35  launched 6 "fan failing one"
            13:42:35  6 failed: API Error: 400 QF stand-in refuses this request on purpose
            13:42:38  5 finished: SLOW-FINAL slept.
            13:42:41  4 finished: LEAF-FINAL-ANSWER the leaf finished its tool call.

            """)
    }

    /// `recordings/room/limits/` holds the stand-in session `tools/standin six --limits 1797156000`, on Claude Code
    /// 2.1.341: three posts. Claude Code tells the mod the limits at the session's start, so each post carries the
    /// stand-in's one window, the week, which resets 1,797,156,000 seconds after 1970: 10:00:00 UTC on Sunday
    /// 13 December 2026. The mod's own test, `checks/room-limits.test.mjs`, makes the same posts.
    @Test("A session's posts with its limits decode, and say the stand-in's week from the first post on")
    func limits() throws {
        let posts = try Self.recorded("limits")
        let stand = Date(timeIntervalSince1970: 1_797_156_000)
        let said = [LimitSaid(kind: "seven_day", resetsAt: stand)]
        #expect(posts.map(\.body.session.limits) == [said, said, said])
        let week = SessionWeek.resets(ResetTime(stand))
        var room = Room()
        var weeks: [SessionWeek] = []
        for post in posts {
            _ = room.take(post.body, from: post.pid, at: post.at)
            weeks.append(room.week(of: post.pid))
        }
        #expect(weeks == [week, week, week])
    }
}
