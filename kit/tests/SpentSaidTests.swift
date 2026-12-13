import Foundation
import Kit
import Testing

/// The three fields of a post that say costs, read leniently: anything but a number from 0 to a million, and a
/// conversation that is not a string, read as not said, and the row and the post still read.
@Suite("The costs a post says")
struct SpentSaidTests {
    static func post(_ session: String, _ agents: [String]) throws -> SessionPost {
        let json = #"{"session": {"id": "s"\#(session)}, "agents": [\#(agents.joined(separator: ", "))]}"#
        return try JSONDecoder().decode(SessionPost.self, from: Data(json.utf8))
    }

    static func row(_ id: String, cost: String) -> String {
        #"{"id": "\#(id)", "kind": "subagent", "status": "running", "startedAt": 1796911200000, "cost": \#(cost)}"#
    }

    @Test("A cost from 0 to a million, and a conversation, read as said")
    func said() throws {
        let post = try Self.post(#", "cost": 3090.25, "conversation": "c1""#, [Self.row("a", cost: "0"), Self.row("b", cost: "1000000"), Self.row("c", cost: "0.0008320000000000001")])
        #expect(post.session.cost == 3090.25)
        #expect(post.session.conversation == "c1")
        #expect(post.agents.map(\.cost) == [0, 1_000_000, 0.0008320000000000001])
    }

    @Test("A cost that is not such a number, and a conversation that is not a string, read as not said and refuse nothing", arguments: [
        #""0.5""#, "-0.01", "1000000.01", "true", "null", "{}", "[1]", "1e400",
    ])
    func notSaid(cost: String) throws {
        let post = try Self.post(#", "cost": \#(cost), "conversation": 5"#, [Self.row("a", cost: cost)])
        #expect(post.session.cost == nil)
        #expect(post.session.conversation == nil)
        #expect(post.agents.map(\.id) == ["a"])
        #expect(post.agents.first?.cost == nil)
        #expect(post.refused.isEmpty)
    }
}
