import Foundation
import Kit
import Testing

/// A post's times and counts are held where it is decoded, so the Room never does arithmetic on a number
/// that overflows. A time is milliseconds from 1970 to the year 2100, 0 to 4 102 444 800 000, and a count is
/// 0 to a thousand million. Each value below is written by hand at an edge or far beyond it. A row that holds
/// one past an edge is refused alone: the post decodes without it, and names it.
@Suite("The Room's numbers")
struct RoomBoundsTests {
    /// 1 January 2100, 00:00 UTC, in milliseconds since 1970.
    static let year2100: Int64 = 4_102_444_800_000

    static func decode(_ fields: String) throws -> SessionPost {
        let agent = #"{"id": "a1", "kind": "subagent", "status": "running", \#(fields)}"#
        return try JSONDecoder().decode(SessionPost.self, from: Data(#"{"session": {"id": "s"}, "agents": [\#(agent)]}"#.utf8))
    }

    @Test("A time from 1970 to the year 2100 and a count from 0 to a thousand million are read as they came")
    func edges() throws {
        let agent = try #require(Self.decode("""
            "startedAt": 0, "endedAt": \(Self.year2100), "doing": {"phase": "tool", "since": 0, "tool": {"name": "Bash", "others": 1000000000}},
            "context": {"tokens": 1000000000, "window": 0},
            "lines": [{"t": \(Self.year2100), "kind": "ran", "tool": "Bash", "ms": \(Self.year2100)},
                      {"t": 0, "kind": "compacted", "before": 1000000000, "after": 0}]
            """).agents.first)
        #expect([agent.startedAt, agent.endedAt, agent.doing?.since] == [0, Self.year2100, 0])
        #expect([agent.context?.tokens, agent.context?.window, agent.doing?.tool?.others] == [1_000_000_000, 0, 1_000_000_000])
        #expect(agent.lines?.map(\.what) == [
            .ran(tool: "Bash", caption: nil, result: nil, ok: nil, ms: Self.year2100),
            .compacted(before: 1_000_000_000, after: 0),
        ])
    }

    static let pastAnEdge = ["-1", "4102444800001", "-9223372036854775808", "9223372036854775807"]

    /// The rows the post refused, by id, when it holds only the row these fields make.
    static func refused(_ fields: String) throws -> [String?] {
        let post = try decode(fields)
        #expect(post.agents.isEmpty, "\(fields)")
        return post.refused.map(\.id)
    }

    @Test("A time before 1970 or after the year 2100 refuses its row", arguments: pastAnEdge)
    func time(_ n: String) throws {
        for fields in [
            #""startedAt": \#(n)"#,
            #""startedAt": 0, "endedAt": \#(n)"#,
            #""startedAt": 0, "doing": {"phase": "thinking", "since": \#(n)}"#,
            #""startedAt": 0, "lines": [{"t": \#(n), "kind": "said", "text": "x"}]"#,
            #""startedAt": 0, "lines": [{"t": 0, "kind": "ran", "ms": \#(n)}]"#,
        ] {
            #expect(try Self.refused(fields) == ["a1"], "\(fields)")
        }
    }

    @Test("A line's time to run past the year 2100, even far past what a whole number holds, refuses its row")
    func hugeMs() throws {
        #expect(try Self.refused(#""startedAt": 0, "lines": [{"t": 0, "kind": "ran", "ms": 1e300}]"#) == ["a1"])
    }

    @Test("A count below 0 or over a thousand million refuses its row", arguments: ["-1", "1000000001", "-9223372036854775808", "9223372036854775807"])
    func count(_ n: String) throws {
        for fields in [
            #""startedAt": 0, "context": {"tokens": \#(n), "window": 200000}"#,
            #""startedAt": 0, "context": {"tokens": 1, "window": \#(n)}"#,
            #""startedAt": 0, "doing": {"phase": "tool", "since": 0, "tool": {"name": "Bash", "others": \#(n)}}"#,
            #""startedAt": 0, "lines": [{"t": 0, "kind": "compacted", "before": \#(n), "after": 0}]"#,
            #""startedAt": 0, "lines": [{"t": 0, "kind": "compacted", "before": 0, "after": \#(n)}]"#,
            #""startedAt": 0, "text": \#(n)"#,
        ] {
            #expect(try Self.refused(fields) == ["a1"], "\(fields)")
        }
    }
}
