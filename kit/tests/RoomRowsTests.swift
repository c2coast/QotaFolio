import Foundation
import Kit
import Testing

/// A post is decoded one row at a time, so one row that does not read refuses that row and not the post. The post
/// is refused whole only when it is not JSON, its session does not read, or its `agents` is not a list. Each value
/// below is written by hand.
@Suite("A post's rows, each decoded on its own")
struct RoomRowsTests {
    static func decode(_ json: String) throws -> SessionPost {
        try JSONDecoder().decode(SessionPost.self, from: Data(json.utf8))
    }

    static func row(_ id: String, started: String = "1000") -> String {
        #"{"id": "\#(id)", "kind": "subagent", "status": "running", "startedAt": \#(started)}"#
    }

    @Test("A row that does not read is skipped and named with its id and why, and the rows around it are kept in order")
    func oneBadRow() throws {
        let post = try Self.decode(#"{"session": {"id": "s"}, "agents": [\#(Self.row("a1")), \#(Self.row("a2", started: "-1")), \#(Self.row("a3"))]}"#)
        #expect(post.agents.map(\.id) == ["a1", "a3"])
        #expect(post.refused == [SessionPost.Refused(
            id: "a2", why: "at agents.1.startedAt, -1.0 is not a time from 1970 to the year 2100 in milliseconds.")])
    }

    @Test("A row whose id does not read, or that is not an object, is named with no id")
    func noId() throws {
        let post = try Self.decode(#"{"session": {"id": "s"}, "agents": [{"id": 7, "kind": "subagent"}, 42, \#(Self.row("a1"))]}"#)
        #expect(post.agents.map(\.id) == ["a1"])
        #expect(post.refused.map(\.id) == [nil, nil])
        #expect(post.refused.map { $0.why.hasPrefix("at agents.0") } == [true, false])
        #expect(post.refused.map { $0.why.hasPrefix("at agents.1") } == [false, true])
    }

    @Test("A post that is not JSON, whose session does not read, or whose agents is not a list, is refused whole")
    func refusedWhole() {
        for json in [
            "not json",
            #"{"session": {"name": "no id"}, "agents": [\#(Self.row("a1"))]}"#,
            #"{"session": {"id": "s", "limits": [{"kind": "seven_day", "resetsAt": "2101-01-01T00:00:00Z"}]}, "agents": []}"#,
            #"{"session": {"id": "s"}, "agents": {"a1": \#(Self.row("a1"))}}"#,
            #"{"session": {"id": "s"}}"#,
            #"{"session": {"id": "s", "loaded": -1}, "agents": []}"#,
            #"{"session": {"id": "s", "loaded": 4102444800001}, "agents": []}"#,
        ] {
            #expect(throws: (any Error).self, "\(json)") { try Self.decode(json) }
        }
    }

    @Test("A session's loaded and a row's count of changes to its lines are read as they came")
    func protocolTwo() throws {
        let post = try Self.decode(#"{"session": {"id": "s", "loaded": 4102444800000}, "agents": [{"id": "a1", "kind": "subagent", "status": "running", "startedAt": 0, "text": 1000000000}]}"#)
        #expect(post.session.loaded == 4_102_444_800_000)
        #expect(post.agents.map(\.text) == [1_000_000_000])
        #expect(!post.whole)
    }

    @Test("The reason a post does not read is one line that says where")
    func reason() {
        #expect(SessionPost.reason(CocoaError(.fileReadCorruptFile)) == "it is not JSON.")
        do {
            _ = try Self.decode(#"{"session": {"id": "s", "limits": [{"kind": "seven_day", "resetsAt": "soon"}]}, "agents": []}"#)
            Issue.record("it decoded")
        } catch {
            #expect(SessionPost.reason(error) == "at session.limits.0.resetsAt, soon is not an ISO time from 1970 to the year 2100.")
        }
    }
}
