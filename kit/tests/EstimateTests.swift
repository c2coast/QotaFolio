import Foundation
import Kit
import Testing

/// What a layout takes, in units, worked out by hand on `EstimateWorld`'s record. A usual agent there is 0.8036 units, and a
/// request of the session, on 200,000 tokens of context, is 0.04 read, 0.016 written and 0.01 said: 0.066.
@Suite("A layout's work")
struct EstimateTests {
    /// Seven builders are 7 × 0.8036. The session's part: the launch is 200,000 × 0.2 and seven briefs of 1,000 tokens × 20 a
    /// million, 0.04 + 0.14. Then 16 requests, four for each of four agents, are 1.056. Seven reports of 500 tokens, written
    /// for an hour at 8 and read by half the requests at 0.2, are 0.028 + 0.0056.
    @Test func `the worked case`() throws {
        let estimate = try EstimateWorld.worked().estimate(EstimateWorld.layout(EstimateWorld.builders()))
        #expect(isNear(try estimate.one("builders"), 0.8036))
        #expect(isNear(try estimate.units("builders"), 5.6252))
        #expect(isNear(try estimate.units(.handling), 1.2696))
        #expect(estimate.lines.map(\.line) == ["builders", .handling])
    }

    /// The session's six jobs are 20 requests each, as many as an agent makes, at 0.066: 7.92. Six builders are 4.8216. With six
    /// briefs, 0.12, and six reports, 3,000 × 8 and 3,000 × 8 × 0.2 a million, the session's part is 0.16 + 1.056 + 0.0288. A size
    /// is counted at 0.8 of what it says: the first is 6.336, and builders with a size of 1 are 3.85728.
    @Test func `the same work cut two ways`() throws {
        let itself = #"{"id": "stories", "does": "draws six stories", "session": {"size": {"assumed": 6, "why": "six stories, each like a builder's"}}}"#
        let one = try EstimateWorld.worked().estimate(EstimateWorld.layout(itself))
        #expect(isNear(try one.units("stories"), 6.336))
        #expect(one.lines.count == 1)
        let six = try EstimateWorld.worked().estimate(EstimateWorld.layout(EstimateWorld.builders(6)))
        #expect(isNear(try six.units("builders"), 4.8216))
        #expect(isNear(try six.units(.handling), 1.2448))
        let sized = try EstimateWorld.worked().estimate(EstimateWorld.layout(EstimateWorld.builders(6, #", "size": {"assumed": 1, "why": "one story"}"#)))
        #expect(isNear(try sized.units("builders") + sized.units(.handling), 5.10208))
    }

    /// 7 × 0.8036 is 5.6252. Sizes of 0.3 and 1.4 of it, counted at 0.8, are 1.350048 and 6.300224.
    @Test(arguments: [(0.3, 1.350048), (1.4, 6.300224)])
    func `agents smaller and larger than usual`(size: Double, units: Double) throws {
        let estimate = try EstimateWorld.worked().estimate(EstimateWorld.layout(EstimateWorld.builders(7, #", "size": {"assumed": \#(size), "why": "one line each"}"#)))
        #expect(isNear(try estimate.units("builders"), units))
        #expect(isNear(try estimate.units(.handling), 1.2696))
    }

    // MARK: - What an agent is given

    /// A conversation of 6 requests that starts at 28 thousand tokens, grows by 3 and writes 600 at each. It writes its context
    /// once, 28 + 5 × 3 = 43 thousand, and reads 28 + 31 + 34 + 37 + 40 = 170: 0.215 + 0.034 + 0.072 = 0.321 units. Started at
    /// 38, it writes 53 and reads 38 + 41 + 44 + 47 + 50 = 220: 0.265 + 0.044 + 0.072 = 0.381.
    static func conversations(from start: Int, writes: Int, reads: Int) -> EstimateWorld {
        var world = EstimateWorld()
        world.agents(10, requests: 6, context: (start * 1000, (start + 15) * 1000),
                     tokens: Run.Tokens(input: 0, written5m: writes * 1000, written1h: 0, read: reads * 1000, output: 3600))
        return world
    }

    @Test func `ten thousand tokens more to carry make the conversation that starts ten thousand higher`() throws {
        var low = Self.conversations(from: 28, writes: 43, reads: 170)
        low.files["/w/shared.md"] = .file(bytes: 40_000)
        let high = Self.conversations(from: 38, writes: 53, reads: 220)
        let carrying = try low.estimate(EstimateWorld.layout(EstimateWorld.builders(1, #", "carries": ["/w/shared.md"]"#))).one("builders")
        #expect(isNear(try low.estimate(EstimateWorld.layout(EstimateWorld.builders(1))).one("builders"), 0.321))
        #expect(isNear(carrying, 0.381))
        #expect(isNear(try high.estimate(EstimateWorld.layout(EstimateWorld.builders(1))).one("builders"), carrying))
    }

    /// The usual agent reads 57,000 on its way. Files of 77,000 tokens are 20,000 past that: written, 0.1, and re-read by 10 of
    /// its 20 requests, 0.04. Files of a gigabyte count as 200,000: 1 + 0.4. An agent of twice the size reads 114,000 anyway, and is
    /// 1.6072, counted at 0.8.
    @Test(arguments: [(228_000, "", 0.8036), (308_000, "", 0.9436), (1_000_000_000, "", 2.2036), (308_000, #", "size": {"assumed": 2, "why": "two each"}"#, 1.28576)])
    func `what an agent reads counts past what a usual one reads`(bytes: Int, more: String, units: Double) throws {
        var world = EstimateWorld.worked()
        world.files["/w/docs"] = .folder(["/w/docs/a.md": bytes - 1000, "/w/docs/b.md": 1000])
        #expect(isNear(try world.estimate(EstimateWorld.layout(EstimateWorld.builders(7, #", "reads": ["/w/docs"]"# + more))).one("builders"), units))
    }

    /// Whatever its bytes a picture is 1,500 tokens: 0.0075 written and 19 × 1,500 × 0.2 a million read, 0.0057. A film is none.
    @Test func `a picture is counted as one, and a film is not counted`() throws {
        var world = EstimateWorld.worked()
        world.files = ["/w/mock.png": .file(bytes: 3_000_000), "/w/film.mov": .file(bytes: 9_000_000), "/w/gone.md": .missing]
        let layout = try EstimateWorld.layout(EstimateWorld.builders(7, #", "carries": ["/w/mock.png", "/w/film.mov", "/w/gone.md"]"#))
        #expect(isNear(try world.estimate(layout).one("builders"), 0.8168))
        #expect(world.said(layout).contains("Not counted: /w/gone.md (not there), /w/film.mov (not text), and any use of the account outside this work."))
    }

    /// Eight briefs for four agents are two jobs each, 1.6072. Fewer briefs than agents change nothing.
    @Test func `more briefs than agents make each agent larger`() throws {
        func briefs(_ count: Int) -> String { #", "briefs": [\#(Array(repeating: #"{"text": "Draw."}"#, count: count).joined(separator: ", "))]"# }
        let world = EstimateWorld.worked()
        #expect(isNear(try world.estimate(EstimateWorld.layout(EstimateWorld.builders(4, briefs(8)))).one("builders"), 1.6072))
        #expect(isNear(try world.estimate(EstimateWorld.layout(EstimateWorld.builders(4, briefs(1)))).one("builders"), 0.8036))
    }

    // MARK: - What the session does

    /// Each launch re-reads the context, 0.04. Two agents that report alone: two briefs, 0.04; 8 requests, 0.528; 1,000 tokens of
    /// reports, 0.008 + 1,000 × 4 × 0.2 a million, 0.0008. Three that report together: 0.06, one request, 0.066, and 1,500
    /// tokens, 0.012 + 0.00015. A workflow of forty has no brief and no report of the session's: 0.04 + 0.066.
    @Test func `launches after each other, reports together, and a workflow`() throws {
        let world = EstimateWorld.worked(), usual = #""model": "opus", "effort": "high""#
        func handling(_ lines: String...) throws -> Double { try world.estimate(Takeoff(json: Data(#"{"name": "n", "lines": [\#(lines.joined(separator: ", "))]}"#.utf8))).units(.handling) }
        let two = EstimateWorld.builders(2), alone = 0.04 + 0.04 + 0.528 + 0.0088
        let three = #"\#(usual), "count": {"counted": 3}, "arrive": "together""#, together = 0.04 + 0.06 + 0.066 + 0.01215
        #expect(isNear(try handling(two), alone))
        #expect(isNear(try handling(EstimateWorld.line("checkers", three)), together))
        #expect(isNear(try handling(two, EstimateWorld.line("checkers", three + #", "after": "builders""#)), alone + together))
        #expect(isNear(try handling(EstimateWorld.line("script", #"\#(usual), "count": {"counted": 40}, "kind": "workflow""#)), 0.106))
        // One script starts them all, also those that wait on others of it.
        let script = EstimateWorld.line("script", #"\#(usual), "count": {"counted": 40}, "kind": "workflow""#)
        #expect(isNear(try handling(script, EstimateWorld.line("sorter", #"\#(usual), "count": {"counted": 1}, "kind": "workflow", "after": "script""#)), 0.106))
        // Agents that report to other agents are none of the session's.
        #expect(isNear(try handling(two, EstimateWorld.line("helpers", #"\#(usual), "count": {"counted": 9}, "to": "builders""#)), alone))
    }

    /// Seven builders in one line, or in two that go out at once, are one launch. The second launch of the same seven costs its
    /// own request and its own waking.
    @Test func `lines that go out at once are one launch`() throws {
        let world = EstimateWorld.worked(), more = #""model": "opus", "effort": "high", "count": {"counted": 3}"#
        let one = try world.estimate(EstimateWorld.layout(EstimateWorld.builders(7))).units(.handling)
        #expect(isNear(try world.estimate(EstimateWorld.layout(EstimateWorld.builders(4), EstimateWorld.line("more", more))).units(.handling), one))
        #expect(try world.estimate(EstimateWorld.layout(EstimateWorld.builders(4), EstimateWorld.line("more", more + #", "after": "builders""#))).units(.handling) > one + 0.5)
    }

    /// Ten agents, and five of them were written to once, for a quarter of what a launch takes, 0.2009. All ten launches are
    /// 8.036 and the messages 1.0045: an eighth. Eight builders are 6.4288, and an eighth of that is 0.8036.
    @Test func `agents are asked again at this person's own rate, unless the layout says what is sent back`() throws {
        var world = EstimateWorld()
        for asked in 0..<10 {
            world.agents(1)
            if asked < 5 { world.turn(.message, taking: 0.2009) }
        }
        #expect(isNear(try world.estimate(EstimateWorld.layout(EstimateWorld.builders(8))).units(.later), 0.8036))
        let back = EstimateWorld.line("sent back", #""model": "opus", "effort": "high", "count": {"stated": 2}, "again": "builders""#)
        let estimate = try world.estimate(EstimateWorld.layout(EstimateWorld.builders(8), back))
        #expect(isNear(try estimate.units("sent back"), 0.4018))
        #expect(!estimate.lines.contains { $0.line == .later })
    }

    /// At an eighth, eight builders are asked 0.8036 later, and three checkers, 3 × 0.8036 = 2.4108, are asked 0.30135. What goes back
    /// to the checkers is a line of its own, of two messages at 0.2009. So the builders keep their 0.8036, the checkers lose their
    /// 0.30135, and the messages bring none.
    @Test func `what is sent back to one line leaves the others what they are asked later`() throws {
        var world = EstimateWorld()
        for asked in 0..<10 {
            world.agents(1)
            if asked < 5 { world.turn(.message, taking: 0.2009) }
        }
        world.account("Personal")
        let checkers = EstimateWorld.line("checkers", #""model": "opus", "effort": "high", "count": {"counted": 3}"#)
        let back = EstimateWorld.line("sent back", #""model": "opus", "effort": "high", "count": {"stated": 2}, "again": "checkers""#)
        #expect(isNear(try world.estimate(EstimateWorld.layout(EstimateWorld.builders(8), checkers)).units(.later), 1.10495))
        let layout = try EstimateWorld.layout(EstimateWorld.builders(8), checkers, back), estimate = world.estimate(layout)
        #expect(isNear(try estimate.units(.later), 0.8036))
        #expect(isNear(try estimate.units("sent back"), 0.4018))
        #expect(world.said(layout).contains { $0.hasSuffix("What goes back to checkers is a part of its own, and not in this one.") })
    }

    /// On a Haiku that holds 150,000 tokens every request costs five times as much: 0.01 a million read, so 0.0015, 0.2 for an hour's
    /// write of 2,000, 0.0004, and 0.5 for 500 said, 0.00025. That is 0.00215, and 0.01075 at five times.
    @Test func `a session on Haiku above a hundred thousand tokens`() throws {
        var world = EstimateWorld.worked()
        world.session = CallingSession(model: "claude-haiku-5-5", effort: .high, context: 150_000)
        let script = EstimateWorld.line("script", #""model": "opus", "effort": "high", "count": {"counted": 40}, "kind": "workflow""#)
        #expect(isNear(try world.estimate(EstimateWorld.layout(script)).units(.handling), 0.0075 + 0.01075))
    }

    static func itself(_ size: Double, _ more: String = "") -> String {
        #"{"id": "stories", "does": "draws a story", "session": {"size": {"assumed": \#(size), "why": "one story"}\#(more)}}"#
    }

    /// Size 2 is 40 requests, which write 80,000 tokens to the cache anyway: 40 × 0.066 × 0.8 = 2.112 units. Files of 120,000 tokens are 40,000
    /// past that: 0.32 written for the hour, and 0.16 read again by 20 requests, at 0.8. Files of a gigabyte count as 200,000: 1.6 + 0.8.
    @Test(arguments: [(320_000, 2.112), (480_000, 2.112 + 0.384), (1_000_000_000, 2.112 + 1.92)])
    func `what a session reads counts past what so many requests bring in`(bytes: Int, units: Double) throws {
        var world = EstimateWorld.worked()
        world.files["/w/docs.md"] = .file(bytes: bytes)
        #expect(isNear(try world.estimate(EstimateWorld.layout(Self.itself(2, #", "reads": ["/w/docs.md"]"#))).units("stories"), units))
    }

    /// The eight turns on record are at high, and those at max write 12,000 tokens at each request. With ten of them a request at max is 0.04 + 0.096 +
    /// 0.01 = 0.146. With nine every turn speaks: (8 × 2,000 + 9 × 12,000) / 17 = 7,294 tokens, 0.0584. No agent ran at max, so the requests are
    /// the 20 at high. The session's part while agents run is of every turn either way: with ten, (16 + 120) / 18 = 7,556 tokens, 0.0604.
    @Test(arguments: [(9, 0.05 + 124_000 / 17 * 8e-6), (10, 0.146)])
    func `a session's request is that of its own effort from ten turns on`(turns: Int, request: Double) throws {
        var world = EstimateWorld.worked()
        world.turns(turns, "claude-opus-5-6", "max", written: 12_000)
        world.session = CallingSession(model: "claude-opus-5-6", effort: .max, context: 200_000)
        #expect(isNear(try world.estimate(EstimateWorld.layout(Self.itself(1))).units("stories"), 0.8 * 20 * request))
        let every = 0.05 + Double(16_000 + turns * 12_000) / Double(8 + turns) * 8e-6
        let script = EstimateWorld.line("script", #""model": "opus", "effort": "high", "count": {"counted": 40}, "kind": "workflow""#)
        #expect(isNear(try world.estimate(EstimateWorld.layout(script)).units(.handling), 0.04 + every))
    }

    @Test func `with four turns of sessions, or four agents that say their requests, a session's own work has no figure`() throws {
        var world = EstimateWorld()
        world.agents(10)
        world.turns(4)
        world.account("Personal")
        #expect(try world.said(EstimateWorld.layout(Self.itself(1))).contains { $0.contains("fewer than five turns of your sessions are on record") })
        world.runs.removeAll { $0.kind == .subagent }
        world.turns(1)
        world.agents(4)
        #expect(try world.said(EstimateWorld.layout(Self.itself(1))).contains { $0.contains("fewer than five agents have their requests on record") })
    }

    /// The session is on Fable, of which no agent is on record, so it makes the 20 requests of the usual agent of every model. At Fable's price each is 200,000 ×
    /// 0.2, 2,000 × 16 and 500 × 40 a million: 0.092. A size is counted at 0.8.
    @Test func `a session whose model no agent ran on makes the requests of every model's, at its own price`() throws {
        var world = EstimateWorld.worked()
        world.session = CallingSession(model: "claude-fable-5-2", effort: .high, context: 200_000)
        #expect(isNear(try world.estimate(EstimateWorld.layout(Self.itself(1))).units("stories"), 0.8 * 20 * 0.092))
    }

    // MARK: - The range

    /// The whole is 6.8948 units, 1.379 percent of a week where a point costs 5. Half of it is 0.69 and twice 2.76.
    @Test func `one layout is priced the same twice, from half to twice`() throws {
        let world = EstimateWorld.worked(), layout = try EstimateWorld.layout(EstimateWorld.builders())
        #expect(world.text(layout) == world.text(layout))
        #expect(world.said(layout)[3].hasPrefix("Weekly, takes about 1.4% (0.7 to 2.8%)."))
    }
}
