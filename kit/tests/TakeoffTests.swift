import Foundation
import Kit
import Testing

/// A layout as JSON: what it says, and the sentence for each way to say it wrong.
@Suite("A layout of a body of work")
struct TakeoffTests {
    /// A layout of the line `builders` with these fields of agents, and a session's line beside it.
    static func agents(_ fields: String) -> String {
        #"{"name": "n", "lines": [{"id": "builders", "does": "builds", "agents": {\#(fields)}}, {"id": "own", "does": "draws", "session": {}}]}"#
    }
    static let usual = #""model": "opus", "effort": "high", "count": {"counted": 7}"#

    static func refused(_ json: String) -> String? {
        do { _ = try Takeoff(json: Data(json.utf8)); return nil } catch { return "\(error)" }
    }

    @Test func `the page's own layout reads, each field in its place`() throws {
        let takeoff = try Takeoff(json: Data(#"""
        {"name": "seven stories", "source": ["/w/tickets/"], "leftOut": ["Changes asked for after the stories are seen."],
         "lines": [
          {"id": "builders", "does": "builds one story from its ticket", "quote": "one builder each",
           "agents": {"model": "opus", "effort": "high", "count": {"counted": 7}, "type": "general-purpose", "kind": "subagent",
             "briefs": [{"path": "/w/tickets/02.md"}], "carries": ["/w/tickets/shared.md"], "reads": [], "returns": 2000,
             "to": "session", "arrive": "alone",
             "size": {"assumed": 1.4, "why": "each story has five scenes, and a check at the end"}}},
          {"id": "sent back", "does": "corrects its build after a failed check",
           "agents": {"model": "session", "effort": "session", "count": {"between": [0, 2], "why": "how many checks fail"}, "again": "builders", "after": "builders"}},
          {"id": "stories 01 and 04", "does": "draws two stories itself",
           "session": {"size": {"assumed": 2, "why": "two stories, each like a builder's"}, "brief": {"text": "Draw stories 01 and 04."}, "reads": ["/w/tickets/01.md"]}}]}
        """#.utf8))
        guard case .agents(let builders) = takeoff.lines[0].work, case .agents(let back) = takeoff.lines[1].work, case .session(let own) = takeoff.lines[2].work else {
            Issue.record("the lines are of other kinds")
            return
        }
        #expect(takeoff.lines[0].quote == "one builder each")
        #expect(builders.count == .counted(7) && builders.returns == 2000 && builders.to == nil && builders.arrive == .alone && builders.type == "general-purpose")
        #expect(builders.size?.times == 1.4)
        #expect(back.model == nil && back.effort == nil && back.count == .between(0, 2, why: "how many checks fail") && back.again == "builders" && back.after == "builders")
        #expect(own.brief == .text("Draw stories 01 and 04."))
        #expect(takeoff.paths == ["/w/tickets/", "/w/tickets/02.md", "/w/tickets/shared.md", "/w/tickets/01.md"])
    }

    static let quantity = #"It is a number with where it came from, such as {"counted": 7}."#
    static let size = #"It is what one takes against a usual agent, in tenths from 0.1 to 10, with why, such as {"assumed": 1.4, "why": "each has five scenes"}."#
    static let brief = #"A brief is a file, {"path": "/work/ticket.md"}, or its words, {"text": "Draw story 01."}."#

    /// Fields of the line `builders`, and what is said of them after its name.
    static let refusals: [(fields: String, says: String)] = [
        (#""effort": "high", "count": {"counted": 7}"#, "model is missing. It is one of fable, opus, sonnet, haiku, session."),
        (#""model": "gpt", "effort": "high", "count": {"counted": 7}"#, #"model is "gpt". It is one of fable, opus, sonnet, haiku, session."#),
        (#""model": "opus", "effort": "ultra", "count": {"counted": 7}"#, #"effort is "ultra". It is one of low, medium, high, xhigh, max, session."#),
        (#""model": "opus", "effort": "high""#, "count is missing. \(quantity)"),
        (#""model": "opus", "effort": "high", "count": 7"#, #"count is a number with where it came from, such as {"counted": 7}."#),
        (#""model": "opus", "effort": "high", "count": {"why": "x"}"#, "count says no number. It has one of counted, stated, assumed and between."),
        (#""model": "opus", "effort": "high", "count": {"counted": 7, "stated": 7}"#, "count says counted and stated. It has one of counted, stated, assumed and between."),
        (#""model": "opus", "effort": "high", "count": {"counted": 7.5}"#, "count holds something that is not a whole number from 0 to 10000. \(quantity)"),
        (#""model": "opus", "effort": "high", "count": {"stated": -1}"#, "count holds something that is not a whole number from 0 to 10000. \(quantity)"),
        (#""model": "opus", "effort": "high", "count": {"counted": 10001}"#, "count holds something that is not a whole number from 0 to 10000. \(quantity)"),
        (#""model": "opus", "effort": "high", "count": {"counted": true}"#, "count holds something that is not a whole number from 0 to 10000. \(quantity)"),
        (#""model": "opus", "effort": "high", "count": {"assumed": 7}"#,
         #"count is assumed with no why. Say it in a few words, such as {"assumed": 7, "why": "one for each module"}."#),
        (#""model": "opus", "effort": "high", "count": {"between": [3, 14]}"#,
         #"count is between with no why. Say it in a few words, such as {"between": [3, 14], "why": "how many findings there are"}."#),
        (#""model": "opus", "effort": "high", "count": {"between": [14, 3], "why": "x"}"#,
         #"count runs from 14 to 3. The lower number comes first, such as {"between": [3, 14], "why": "how many findings there are"}."#),
        (#""model": "opus", "effort": "high", "count": {"between": 3, "why": "x"}"#,
         #"count is between something that is not two numbers. It is the lowest and the highest, such as {"between": [3, 14], "why": "how many findings there are"}."#),
        (#"\#(usual), "size": 2"#, "size is not an object. \(size)"),
        (#"\#(usual), "size": {"counted": 2}"#, "size is counted, and it is always assumed, because it is a judgement and no count of things. \(size)"),
        (#"\#(usual), "size": {"between": [1, 2], "why": "x"}"#, "size is between, and it is always assumed, because it is a judgement and no count of things. \(size)"),
        (#"\#(usual), "size": {"assumed": 1.45, "why": "x"}"#, "size is finer than a tenth. \(size)"),
        (#"\#(usual), "size": {"assumed": 37, "why": "x"}"#, "size is outside 0.1 to 10. \(size)"),
        (#"\#(usual), "size": {"assumed": 0, "why": "x"}"#, "size is outside 0.1 to 10. \(size)"),
        (#"\#(usual), "size": {"assumed": 2}"#, "size is assumed with no why. \(size)"),
        (#"\#(usual), "kind": "swarm""#, #"kind is "swarm". It is one of subagent, workflow, pane."#),
        (#"\#(usual), "arrive": "late""#, #"arrive is "late". It is one of together, alone."#),
        (#"\#(usual), "returns": -5"#, "returns is not such a number. It is the characters of the report that each gives back, a whole number from 0 to 1000000."),
        (#"\#(usual), "briefs": [{}]"#, "briefs holds a brief with neither path nor text. \(brief)"),
        (#"\#(usual), "briefs": [{"path": "/a", "text": "b"}]"#, "briefs holds a brief with both path and text. \(brief)"),
        (#"\#(usual), "briefs": [{"path": "a.md"}]"#, #"briefs holds "a.md", which is not a whole path. A path starts at the root, such as /work/shared.md."#),
        (#"\#(usual), "carries": ["~/a.md"]"#, #"carries holds "~/a.md", which is not a whole path. A path starts at the root, such as /work/shared.md."#),
        (#"\#(usual), "to": "leads""#, #"to names "leads", and no line of agents has that id. It is "session" or the id of a line of agents."#),
        (#"\#(usual), "to": "own""#, #"to names "own", and no line of agents has that id. It is "session" or the id of a line of agents."#),
        (usual + #", "to": "builders""#,
         #"to names "builders", and following to from line to line comes back to a line it has passed. Agents report to whoever launched them, and in the end to the session."#),
        (#"\#(usual), "after": "leads""#, #"after names "leads", and no line has that id. It is the id of the line that has to end first."#),
        (#"\#(usual), "after": "builders""#, #"after names "builders", and following after from line to line comes back to a line it has passed. A line cannot wait on itself."#),
        (#"\#(usual), "again": "own""#, #"again names "own", and no line of agents has that id. It is the id of the line whose agents are written to again."#),
        (#"\#(usual), "again": "builders""#, #"again names "builders", and that line is an again line itself. It is the id of the line whose agents are written to again."#),
    ]

    @Test(arguments: refusals)
    func `a field that does not read is said by its line and its name, with its form`(fields: String, says: String) {
        #expect(Self.refused(Self.agents(fields)) == #"Line "builders": "# + says)
    }

    @Test func `a field that nothing reads is said with those that are`() {
        #expect(Self.refused(Self.agents(Self.usual + #", "return": 5"#)) == #"Line "builders" has a field "return", which nothing reads."#
            + " Its fields are model, effort, count, again, after, type, kind, size, briefs, carries, reads, returns, to and arrive.")
        // Only a head-count says minutes.
        #expect(Self.refused(Self.agents(Self.usual + #", "minutes": 60"#))?.hasPrefix(#"Line "builders" has a field "minutes","#) == true)
        #expect(Self.refused(#"{"name": "n", "note": "x", "lines": []}"#) == #"The layout has a field "note", which nothing reads. Its fields are name, source, leftOut and lines."#)
    }

    @Test(arguments: [
        ("seven builders", "The layout is not JSON."), ("[]", "The layout is not an object."), (#"{"name": "n"}"#, "The layout: lines is not a list of 1 to 100 lines."),
        (#"{"name": "n", "lines": []}"#, "The layout: lines is not a list of 1 to 100 lines."),
    ])
    func `text that is no layout is told the form`(json: String, says: String) {
        #expect(Self.refused(json) == says + #" It is one object, such as {"name": "seven stories", "lines": [{"id": "builders", "does": "builds one story", "#
            + #""agents": {"model": "opus", "effort": "high", "count": {"counted": 7}}}]}."#)
    }

    /// The lines of a layout, whole, and what is said of them.
    @Test(arguments: [
        (#"{"does": "x", "session": {}}"#, "Line 1: id is missing. It is a short name that no other line has."),
        (#"{"id": "a", "session": {}}"#, #"Line "a": does is missing. It says in a few words what the line does, such as "builds one story from its ticket"."#),
        (#"{"id": " ", "does": "x", "session": {}}"#, "Line 1: id is not a text with something in it. It is a short name that no other line has."),
        (#"{"id": "session", "does": "x", "session": {}}"#, #"Line "session": the id "session" stands for the calling session. Give the line another name."#),
        (#"{"id": "a", "does": "x"}"#, #"Line "a" has neither agents nor session. It has one of the two: agents for work that agents do, session for work that the session does itself."#),
        (#"{"id": "a", "does": "x", "agents": {}, "session": {}}"#, #"Line "a" has both agents and session. It has one of the two, and what the other does is a line of its own."#),
        (#"{"id": "a", "does": "x", "session": {}}, {"id": "a", "does": "y", "session": {}}"#, #"Two lines have the id "a". Each line has an id that no other has."#),
        (#"{"id": "a", "does": "x", "session": {"size": {"assumed": 2, "why": "x"}, "count": {"counted": 1}}}"#,
         #"Line "a" has a field "count", which nothing reads. Its fields are size, brief and reads."#),
    ])
    func `a line that does not read`(lines: String, says: String) {
        #expect(Self.refused(#"{"name": "n", "lines": [\#(lines)]}"#) == says)
    }

    @Test func `a long id, or one over several lines, is said on one line and cut`() {
        #expect(Self.refused(#"{"name": "n", "lines": [{"id": "a\n\#(String(repeating: "b", count: 60))", "does": "x"}]}"#)?.hasPrefix("Line \"a " + String(repeating: "b", count: 37) + "…\" has neither") == true)
    }
}

extension LineID: @retroactive ExpressibleByStringLiteral {
    public init(stringLiteral id: String) { self = .layout(id) }
}
