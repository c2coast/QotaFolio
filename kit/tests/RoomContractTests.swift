import Foundation
import Kit
import Testing

/// The one place where the mod and Kit meet on real bytes. `recordings/room/three-levels/posts.jsonl` holds the
/// 51 posts the mod sent from a stand-in session on Claude Code 2.1.334, in order, each as
/// `{"at": <ms the hub got it>, "pid": 1000, "body": <the post>}`. The mod's own test, `checks/room.test.mjs`,
/// makes the same stream. A field renamed on either side fails here.
///
/// The stand-in's script: the main loop (opus-5-5, medium) launches a chain three levels deep, "chain level
/// one" (its own dials), "chain level two" (sonnet, low) and "chain level three" (haiku, its parent's low),
/// whose leaf runs one Bash call of a second. Then it launches three at once: "fan quick leaf" (haiku, high),
/// which does what the leaf did; "fan slow sleeper" (sonnet), which sleeps three seconds; and "fan failing
/// one", which the stand-in refuses. Every text below is written out by hand from that script, the times in
/// the posts, and the Room's words, asked in UTC. The session has no name, so the room is named after the
/// last folder of its `cwd`, `work`. Every context is about 1% of a window of a million tokens, except the
/// failing one's, which no request measured.
@Suite("The mod's recorded posts, read by Kit")
struct RoomContractTests {
    struct Recorded: Decodable {
        var at: Int64
        var pid: Int32
        var body: SessionPost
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

    @Test("Every post decodes, the first finds no seat and the rest find it, and the room reads as the script ran")
    func replay() throws {
        let posts = try Self.recorded()
        #expect(posts.count == 51)
        var room = Room()
        var fresh: [Bool] = []
        func take(_ posts: ArraySlice<Recorded>) {
            for post in posts { fresh.append(room.take(post.body, from: post.pid, at: post.at)) }
        }

        // After the 19th post the leaf runs its Bash call, and each agent above it waits on it. 01:25:45 UTC.
        take(posts[..<19])
        let deep: Int64 = 1_796_865_945_000
        #expect(room.text(for: Self.asker, agent: nil, width: nil, at: deep, zone: Self.utc) == """
            room · work · 01:25:45 · 3 agents: 3 at work
            lead · opus-5-5 medium · 1% · waiting on its agent · 5s
              1 chain level one · opus-5-5 medium · 1% · waiting on its agent · 5s
                2 chain level two · sonnet-5-5 low · 1% · waiting on its agent · 5s
                  3 chain level three · haiku-5-5 low · 1% · running Bash "leaf echo after a second" · 0s

            """)
        #expect(room.text(for: Self.asker, agent: "3", width: nil, at: deep, zone: Self.utc) == """
            3 chain level three · haiku-5-5 low · 1% · running Bash "leaf echo after a second" · 0s
            launched by 2 at 01:25:39
            01:25:39  from 2: QF-DEPTH 0
            01:25:40  Leaf line 0. Leaf line 1. Leaf line 2. Leaf line 3. Leaf line 4. Leaf line 5. Leaf line 6. Leaf line 7.

            """)

        // After the last post every agent has ended but the main loop, which is idle. 01:25:55 UTC.
        take(posts[19...])
        let end: Int64 = 1_796_865_955_000
        #expect(room.text(for: Self.asker, agent: nil, width: nil, at: end, zone: Self.utc) == """
            room · work · 01:25:55 · 6 agents: 5 finished, 1 failed
            lead · opus-5-5 medium · 1% · idle · 2s
              1 chain level one · opus-5-5 medium · 1% · finished 8s ago: "LEVEL-1-FINAL child said:"
                2 chain level two · sonnet-5-5 low · 1% · finished 9s ago: "LEVEL-2-FINAL child said:"
                  3 chain level three · haiku-5-5 low · 1% · finished 9s ago: "LEAF-FINAL-ANSWER the leaf finished its tool call."
              4 fan quick leaf · haiku-5-5 high · 1% · finished 2s ago: "LEAF-FINAL-ANSWER the leaf finished its tool call."
              5 fan slow sleeper · sonnet-5-5 medium · 1% · finished 5s ago: "SLOW-FINAL slept."
              6 fan failing one · opus-5-5 medium · ctx – · failed 8s ago: "API Error: 400 QF stand-in refuses this request on purpose"

            """)
        #expect(room.text(for: Self.asker, agent: "lead", width: nil, at: end, zone: Self.utc) == """
            lead · opus-5-5 medium · 1% · idle · 2s
            started at 01:25:38 · its agents: 1 (finished), 4 (finished), 5 (finished), 6 (failed)
            01:25:38  from user: QF-ROOM
            01:25:38  Main launches a chain three levels deep.
            01:25:39  launched 1 "chain level one"
            01:25:46  1 finished: LEVEL-1-FINAL child said:
            01:25:46  Main launches three at once.
            01:25:46  launched 4 "fan quick leaf"
            01:25:46  launched 5 "fan slow sleeper"
            01:25:46  launched 6 "fan failing one"
            01:25:46  6 failed: API Error: 400 QF stand-in refuses this request on purpose
            01:25:49  5 finished: SLOW-FINAL slept.
            01:25:52  4 finished: LEAF-FINAL-ANSWER the leaf finished its tool call.
            01:25:52  ROOM-FINAL main is done.

            """)
        #expect(fresh == [true] + Array(repeating: false, count: 50))
    }

    /// `recordings/room/limits/` holds the stand-in session `tools/standin six --limits 1797156000`, on Claude Code
    /// 2.1.334: three posts. The first left before Claude Code had an answer, so it carries no limits. The other two
    /// carry the stand-in's one window, the week, which resets 1,797,156,000 seconds after 1970: 10:00:00 UTC on
    /// Sunday 13 December 2026. The mod's own test, `checks/room-limits.test.mjs`, makes the same posts.
    @Test("A session's posts with its limits decode, and say the stand-in's week from Claude Code's first answer on")
    func limits() throws {
        let posts = try Self.recorded("limits")
        let stand = Date(timeIntervalSince1970: 1_797_156_000)
        let said = [LimitSaid(kind: "seven_day", resetsAt: stand)]
        #expect(posts.map(\.body.session.limits) == [nil, said, said])
        let week = SessionWeek.resets(ResetTime(stand))
        var room = Room()
        var weeks: [SessionWeek] = []
        for post in posts {
            _ = room.take(post.body, from: post.pid, at: post.at)
            weeks.append(room.week(of: post.pid))
        }
        #expect(weeks == [.unknown, week, week])
    }
}
