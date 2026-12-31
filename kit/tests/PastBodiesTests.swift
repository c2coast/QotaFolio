import Foundation
import Kit
import Testing

/// What an estimate learns from past bodies of work. They are of Sonnet, whose usual agent on `EstimateWorld`'s record is 1 unit,
/// so the usual Opus agent of the layouts stays 0.8036 while the bodies set the level and the range.
@Suite("Past bodies of work")
struct PastBodiesTests {
    static func world(_ add: (inout EstimateWorld) -> Void) -> EstimateWorld {
        var world = EstimateWorld.worked()
        add(&world)
        return world
    }

    /// The ten made-up misses are a half and twice, and 1 in the middle. Ten bodies that each took half are, with them, a set of 20
    /// powers of two: −1.25, ten of −1, −0.75, −0.5, −0.3, −0.1, 0.1, 0.3, 0.5, 0.75, 1.25. The level is place 9.5: a half.
    static let half = world { $0.tenBodiesAtHalf() }

    // MARK: - The level

    /// Seven builders are 5.6252 × 0.5. The session's part stays 1.2696, and the whole is 4.0822 units: 0.816 percent. The tenth is
    /// place 1.5, a half, so the bottom is 1 time the likely figure. The ninetieth is place 17.5, 2^0.625 = 1.5422, so the top is
    /// 3.0844 times: 2.518 percent. One builder is 0.0804 percent.
    @Test func `ten past bodies that each took half of what was said`() throws {
        let layout = try EstimateWorld.layout(EstimateWorld.builders()), estimate = Self.half.estimate(layout), said = Self.half.said(layout)
        #expect(isNear(try estimate.units("builders"), 2.8126))
        #expect(isNear(try estimate.units(.handling), 1.2696))
        #expect(said[3] == "Weekly, takes about 0.8% (0.8 to 2.5%). 95% is left until Fri 13:00, so it fits.")
        #expect(said.contains("Each comes to about 0.08%. Your usual Opus agent at high takes about 0.16%: the mean of the latest 10,"
            + " with 20 requests in about 6 minutes on a brief of 4,000 characters."))
    }

    /// A subagent and a workflow's agent are 0.8036 × 0.5. A pane is the 12 units that panes took, and a message the 1 that messages
    /// took. A size is counted at 0.8 on either: 12 × 1.5 × 0.8. A job of the session's own is 1.5236 units, the context in it, and
    /// six of them are 9.1416 × 0.5 × 0.8.
    @Test func `the level is on agents and on the session's own work, and on no pane and no message`() throws {
        var world = Self.half
        world.agents(5, taking: 12, kind: .pane)
        for _ in 0..<5 {
            world.agents(1)
            world.turn(.message, taking: 1)
        }
        let usual = #""model": "opus", "effort": "high", "count": {"counted": 2}"#
        func one(_ more: String, also: String...) throws -> Double {
            let lines = also + [EstimateWorld.line("line", usual + more)]
            return try world.estimate(Takeoff(json: Data(#"{"name": "n", "lines": [\#(lines.joined(separator: ", "))]}"#.utf8))).one("line")
        }
        #expect(isNear(try one(""), 0.4018))
        #expect(isNear(try one(#", "kind": "workflow""#), 0.4018))
        #expect(isNear(try one(#", "kind": "pane""#), 12))
        #expect(isNear(try one(#", "kind": "pane", "size": {"assumed": 1.5, "why": "a long one"}"#), 14.4))
        #expect(isNear(try one(#", "again": "builders""#, also: EstimateWorld.builders()), 1))
        let itself = #"{"id": "stories", "does": "draws six stories", "session": {"size": {"assumed": 6, "why": "six stories"}}}"#
        #expect(isNear(try world.estimate(EstimateWorld.layout(itself)).units("stories"), 3.65664))
    }

    /// Ten Opus agents took 8.036 units and the thirty of the bodies 15, and five of the first were asked for 0.2009 more: 1.0045 of
    /// 23.036. Eight builders are 3.2144 at the level, and what they are asked later is that share of it.
    @Test func `what is asked later follows the agents`() throws {
        var world = EstimateWorld()
        world.tenBodiesAtHalf()
        for asked in 0..<10 {
            world.agents(1)
            if asked < 5 { world.turn(.message, taking: 0.2009) }
        }
        let estimate = try world.estimate(EstimateWorld.layout(EstimateWorld.builders(8)))
        #expect(isNear(try estimate.units("builders"), 3.2144))
        #expect(isNear(try estimate.units(.later), 3.2144 * 1.0045 / 23.036))
    }

    /// Before any has ended, one of size 3 is 3 × 0.8036 × 0.5 × 0.8 = 0.96432. After one that took 3 units it is nine parts of that and
    /// one of what was said: 2.796432. What an agent took is levelled by nothing.
    @Test func `after one agent of the line has ended the level is on what was said before`() throws {
        var world = Self.half
        world.runs.append(EstimateWorld.run("ended", "ended", .subagent, .launch, parent: "c", "claude-opus-5-6", "xhigh", type: nil, at: -40, minutes: 6, requests: 20,
                                            context: (20_000, 77_000), tokens: EstimateWorld.units(3), outcome: .answer, session: nil))
        let layout = try EstimateWorld.layout(EstimateWorld.builders(7, #", "size": {"assumed": 3, "why": "three scenes each"}"#))
        #expect(isNear(try world.estimate(layout).one("builders"), 0.96432))
        world.ran = ["builders": ["ended"]]
        #expect(isNear(try world.estimate(layout).one("builders"), 2.796432))
    }

    /// Three agents of 1 unit where the usual one is 1 miss by nothing, and the level is 1. An agent of 100 units moves the usual one to
    /// 110/11 = 10 when it ended a minute before the body began. The body then took a tenth, and of eleven values the middle one is
    /// 2^−0.1. When it ended a minute after, it is none of the body's past.
    @Test(arguments: [(-1.0, pow(2, -0.1)), (1.0, 1.0)])
    func `a body is said from only what had ended before it began`(minutes: Double, level: Double) throws {
        let world = Self.world {
            $0.usualSonnet()
            $0.body("lead", at: -20_000, taking: [1, 1, 1])
            $0.rows.append(EstimateWorld.sonnet("dear", 100, endedAt: -20_000 + minutes))
        }
        #expect(isNear(try world.estimate(EstimateWorld.layout(EstimateWorld.builders())).units("builders"), 5.6252 * level))
    }

    /// The latest hundred began before any of them had ended, fifty that took half and fifty that took twice what was said. With the
    /// made-up ones their middle is place 54.5, between −0.1 and 0.1: a level of 1. One more that took half ended five minutes before
    /// them. If it counted, the middle would be place 55 of 111, 2^−0.1.
    @Test func `the latest hundred bodies are learned from, and none before them`() throws {
        let world = Self.world { world in
            world.usualSonnet()
            world.body("oldest", at: -20_005, taking: [0.5, 0.5, 0.5])
            for lead in 0..<50 {
                world.body("h\(lead)", at: -20_000, taking: [0.5, 0.5, 0.5])
                world.body("t\(lead)", at: -20_000, taking: [2, 2, 2])
            }
        }
        let layout = try EstimateWorld.layout(EstimateWorld.builders())
        #expect(isNear(try world.estimate(layout).units("builders"), 5.6252))
        #expect(world.text(layout).contains("learned from your latest 100 bodies of work"))
    }

    // MARK: - Where a body ends

    /// Two agents go out at once and end after ten minutes.
    static func two(_ add: (inout EstimateWorld) -> Void) -> EstimateWorld {
        world {
            $0.usualSonnet()
            $0.body("lead", at: -20_000, taking: [1, 1])
            add(&$0)
        }
    }

    static func hasBodyOfThree(_ world: EstimateWorld) throws -> Bool {
        let text = try world.text(EstimateWorld.layout(EstimateWorld.builders()))
        let has = text.contains("lean on one of your past bodies of work of three agents or more"), hasNone = text.contains("because no past body of work of yours of three agents or more")
        #expect(has != hasNone)
        return has
    }

    @Test func `an agent that starts nine minutes after the last end is of the body, and one after eleven is not`() throws {
        #expect(try Self.hasBodyOfThree(Self.two { $0.body("lead", at: -19_981, taking: [1]) }))
        #expect(try !Self.hasBodyOfThree(Self.two { $0.body("lead", at: -19_979, taking: [1]) }))
    }

    @Test func `an agent of an agent, of another session, and one that only the older table holds are not of the body`() throws {
        #expect(try !Self.hasBodyOfThree(Self.two { $0.body($0.runs.last!.agent, at: -19_995, taking: [1], in: "lead") }))
        #expect(try !Self.hasBodyOfThree(Self.two { $0.body("other", at: -19_995, taking: [1]) }))
        #expect(try !Self.hasBodyOfThree(Self.two { $0.rows.append(EstimateWorld.sonnet("old", 1, endedAt: -19_990)) }))
    }

    /// The second agent is written to a minute after its report, at -19,989, for two minutes. The third starts at -19,979, eight minutes after
    /// that, and eleven after the last launch ended.
    @Test func `an agent that is written to again ended when its launch did`() throws {
        #expect(try !Self.hasBodyOfThree(Self.two {
            $0.turn(.message, taking: 1)
            $0.body("lead", at: -19_979, taking: [1])
        }))
    }

    /// Its last agent ended nine minutes ago, and then eleven.
    @Test func `a body counts once it has been quiet for ten minutes`() throws {
        func world(_ start: Double) -> EstimateWorld {
            Self.world {
                $0.usualSonnet()
                $0.body("lead", at: start, taking: [1, 1, 1])
            }
        }
        #expect(try !Self.hasBodyOfThree(world(-19)))
        #expect(try Self.hasBodyOfThree(world(-21)))
    }

    // MARK: - The range

    static let bothSizes = world { world in
        world.usualSonnet()
        for lead in 0..<10 {
            world.body("l\(lead)", at: -20_000, taking: [0.5, 0.5, 0.5])
            world.body("p\(lead)", at: -20_000, taking: [0.25, 0.25])
        }
        world.agents(5, taking: 12, kind: .pane)
    }

    /// Beside the ten bodies of three are ten of two, whose agents took a quarter, and five of one, the later of the ten Opus agents,
    /// that took what was said. With the made-up ones that is a set of 25, ten of −2 first. Its tenth, place 2, is 2^−2, and its
    /// ninetieth, place 22, 2^0.5. Over the level of a half they are 0.5 and 2.828.
    ///
    /// - Two builders of size 10 are 6.4288 units and the session's part 0.6168: 7.0456, 1.409 percent, from 0.705 to 3.985.
    /// - Three are 9.6432 and 0.9058: 10.549, 2.11 percent. Their range is the larger bodies', from 1 to 3.0844 times: to 6.508.
    /// - One pane is 12 units. Its brief, its four requests and its report are 0.04 + 0.02 + 0.264 + 0.0042: 12.3282, 2.466 percent.
    ///   No body holds a pane, so its range is half to twice: 1.233 to 4.931.
    @Test(arguments: [
        ("subagent", 2, "about 1.4% (0.7 to 4%)", "The range leans on 15 of your past bodies of work of one or two agents and, while they are few, on a fixed start of half to twice."),
        ("subagent", 3, "about 2.1% (2.1 to 7%)", "The likely figure and the range lean on 10 of your past bodies of work of three agents or more and, while they are few, on a fixed start of half to twice."),
        ("pane", 1, "about 2.5% (1.2 to 5%)", "The range is from half to twice the likely figure. That width is fixed, and not learned from your own estimates yet. For work in panes, a range like this is not tested."),
    ])
    func `the range is that of bodies of the layout's size`(kind: String, count: Int, takes: String, says: String) throws {
        let world = Self.bothSizes
        let size = kind == "pane" ? "" : #", "size": {"assumed": 10, "why": "ten stories"}"#
        let said = try world.said(EstimateWorld.layout(EstimateWorld.line("line", #""model": "opus", "effort": "high", "count": {"counted": \#(count)}, "kind": "\#(kind)"\#(size)"#)))
        #expect(said[3].hasPrefix("Weekly, takes \(takes)"), "\(said[3])")
        #expect(said.contains { $0.hasPrefix(says) }, "\(said.suffix(6))")
    }

    /// A builder is a body of one, whatever it launches itself. A pane is in no body, and the three that it launches are one of three.
    /// Agents are at the level of a half either way.
    @Test(arguments: [
        ("subagent", 2, "The range leans on 15 of your past bodies of work of one or two agents and"),
        ("pane", 3, "The likely figure and the range lean on 10 of your past bodies of work of three agents or more and"),
    ])
    func `agents that an agent launches are levelled and not counted, and those of a pane are both`(kind: String, count: Int, says: String) throws {
        let layout = try EstimateWorld.layout(
            EstimateWorld.builders(1, #", "kind": "\#(kind)""#),
            EstimateWorld.line("checkers", #""model": "opus", "effort": "high", "count": {"counted": \#(count)}, "to": "builders""#))
        #expect(isNear(try Self.bothSizes.estimate(layout).one("checkers"), 0.4018))
        let said = Self.bothSizes.said(layout)
        #expect(said.contains { $0.hasPrefix(says) }, "\(said.suffix(6))")
    }

    /// Sixty bodies of one agent took a quarter of what was said, and forty of three took all of it, which is a level of 1. A later body
    /// of one took all of it too. The set of the small ones is 71 powers of two: sixty of −2, −1.25, −0.75, −0.5, −0.3, −0.1, 0, and the
    /// rest above. Its tenth is a quarter, and its ninetieth, place 63.4, 2^−0.22 = 0.86: below the likely figure.
    ///
    /// The usual Opus agent is 1 unit here, so two of size 10 are 16 units, 3.2 percent. The bottom is 0.8 and the top is the likely figure
    /// itself, where 0.86 of it is 2.7, which would fit in the 3 that are left.
    ///
    /// Of the 61 the later body alone was held. The sixty began when nothing was known, and a quarter is below half to twice. It began
    /// when the range was from a quarter to 1, and took 1.
    @Test func `the likely figure is never outside its range`() throws {
        var world = EstimateWorld()
        world.usualSonnet()
        for lead in 0..<60 { world.body("one\(lead)", at: -20_000, taking: [0.25]) }
        for lead in 0..<40 { world.body("three\(lead)", at: -19_995, taking: [1, 1, 1]) }
        world.body("later", at: -15_000, taking: [1])
        for place in 0..<10 { world.rows.append(LadderTests.row("b\(place)", 1)) }
        world.account("Personal", used: 97)
        let said = try world.said(EstimateWorld.layout(EstimateWorld.builders(2, #", "size": {"assumed": 10, "why": "ten stories"}"#)))
        #expect(said[3].hasPrefix("Weekly, takes about 3% (0.8 to 3%)"), "\(said[3])")
        #expect(said[3].hasSuffix("3% is left until Fri 13:00, so it does not fit before then."), "\(said[3])")
        #expect(said.contains { $0.hasPrefix("The range is learned from your latest 61 bodies of work of one or two agents,") && $0.contains("held 1 of them.") })
    }

    // MARK: - What is said of it

    /// Twenty bodies at once, where nothing was known, took half: the very bottom of half to twice, so they were held. Their agents, 0.5
    /// units each, are then the latest fifty. Ten bodies later took 1.1 for each: 2.2 times. The set of twenty at 2^−1 and the made-up
    /// ten has its ninetieth at place 26.5, 2^0.4 = 1.32, so none of the ten was held. The level is the middle of forty, place 19.5: a half.
    static let thirty = world { world in
        world.usualSonnet()
        for lead in 0..<20 { world.body("a\(lead)", at: -20_000, taking: [0.5, 0.5, 0.5]) }
        for lead in 0..<10 { world.body("b\(lead)", at: -15_000, taking: [1.1, 1.1, 1.1]) }
    }

    static let learned = "The range is learned from your latest 30 bodies of work of three agents or more, each said again from only what was on record before it. A range made that way held 20 of them."
    static let body = " A body of work is what one session launched until ten quiet minutes."
    static let came = "Your past bodies of work of three agents or more came to 0.50 of their usual agents, at the middle, so"

    @Test func `from thirty bodies on the range is learned, and the level is said`() throws {
        let said = try Self.thirty.said(EstimateWorld.layout(EstimateWorld.builders()))
        #expect(said.contains(Self.learned + Self.body))
        #expect(said.contains(Self.came + " each agent here that has not run yet is counted at that."))
    }

    @Test func `the level is said of the lines that it is on, and a number not known yet makes the range wider`() throws {
        var world = Self.thirty
        world.agents(5, taking: 12, kind: .pane)
        let itself = #"{"id": "stories", "does": "draws a story", "session": {"size": {"assumed": 1, "why": "one story"}}}"#
        let pane = EstimateWorld.line("pane", #""model": "opus", "effort": "high", "count": {"counted": 1}, "kind": "pane""#)
        let open = EstimateWorld.line("checkers", #""model": "opus", "effort": "high", "count": {"between": [3, 5], "why": "how many findings"}"#)
        let all = try world.said(EstimateWorld.layout(open, pane, itself))
        #expect(all.contains(Self.learned + " The range is wider where a number is not known yet." + Self.body
            + " For work in panes and work that a session does itself, a range like this is not tested."))
        #expect(all.contains(Self.came + " each agent here that is no pane and has not run yet, and the work that this session does itself, is counted at that."))
        #expect(try world.said(EstimateWorld.layout(itself)).contains(Self.came + " the work that this session does itself is counted at that."))
        #expect(try !world.text(EstimateWorld.layout(pane)).contains("came to 0.50"))
        // Work of the session's own that has no figure is counted at nothing.
        let unsized = #"{"id": "stories", "does": "draws a story", "session": {}}"#
        #expect(try world.said(EstimateWorld.layout(EstimateWorld.builders(), unsized)).contains(Self.came + " each agent here that has not run yet is counted at that."))
    }

    /// Thirty bodies that took what was said leave the level at 1, and there is nothing to say of it. At 0.97 a part prints a price that
    /// is not the usual agent's, and the level is why.
    @Test(arguments: [(1, nil), (0.97, "came to 0.97 of their usual agents")])
    func `a level that prints as one is not said, and any other is`(took: Double, says: String?) throws {
        let world = Self.world { world in
            world.usualSonnet()
            for lead in 0..<30 { world.body("a\(lead)", at: -20_000, taking: [took, took, took]) }
        }
        let text = try world.text(EstimateWorld.layout(EstimateWorld.builders()))
        #expect(text.contains("A range made that way held 30 of them."))
        #expect(text.contains(says ?? "came to") == (says != nil))
    }

    /// The usual Opus agents are of the older table, so no body of one or two is on record. The fixed half and twice, over the level of a
    /// half, are 1 and 4 times the likely figure.
    @Test func `a fixed width around a learned level says its own ends`() throws {
        var world = EstimateWorld()
        world.tenBodiesAtHalf()
        for place in 0..<10 { world.rows.append(LadderTests.row("b\(place)", 1)) }
        world.account("Personal")
        let said = try world.said(EstimateWorld.layout(EstimateWorld.builders(2)))
        #expect(said.contains("The range is from 1 to 4 times the likely figure. That width is fixed, because no past body of work of yours of one or two agents can be held against earlier work yet."))
        #expect(said.contains("The likely figure leans on 10 of your past bodies of work of three agents or more and, while they are few, on your usual agents as they are."))
    }

    // MARK: - The score

    /// Sonnet's usual agent is 1. Two sessions at once have three agents each, of 0.5 and of 0.4: 1.5 and 1.2 units where 3 was said, so
    /// 2^−1 and 2^−1.32. A third, later, has three of 0.7, 2.1 units. The usual agent is then (10 + 1.5 + 1.2) / 16 = 0.79375, and 2.38125
    /// is said. That is 1.134 times what it took. The engine knows the two bodies: with the made-up ten the middle of its set is
    /// between −0.3 and −0.1, 2^−0.2, so it says 2.073, and 2.1 is above that.
    ///
    /// - Said over took: 8.38125 / 4.8 = 1.75, and with the engine's 8.073 it is 1.68.
    /// - Off by, the middle of the three: 2. Only the third is off by less than twice.
    /// - Half is the bottom of half to twice, so the first is in it and the second below. A third holds all three.
    /// - The engine's range for the third is 2^−1.272 to 2^0.9, 4.5 from bottom to top. Of 4, 4 and 4.5 the middle is 4.
    /// - Twins: the first two are said alike, a half. The third took most and was said least, twice wrong: 0.5 of 3.
    ///
    /// A fourth session has one agent, and an agent of the first launched three: each is in the sets that hold such.
    @Test func `the score of a small record`() throws {
        var world = EstimateWorld()
        world.usualSonnet()
        world.body("a", at: -20_000, taking: [0.5, 0.5, 0.5])
        let agent = world.runs.last!.agent
        world.body("b", at: -20_000, taking: [0.4, 0.4, 0.4])
        world.body("c", at: -15_000, taking: [0.7, 0.7, 0.7])
        world.body("d", at: -10_000, taking: [1])
        world.body(agent, at: -9000, taking: [1, 1, 1], in: "a")
        let parts = EstimateScore(runs: world.runs, agentRuns: world.rows).text.components(separatedBy: "\n\n")
        let titles = parts.compactMap { $0.split(separator: "\n").first.map(String.init) }
        #expect(titles.contains("Launches of three agents or more, each started within a minute of the one before, by anyone: 4"))
        #expect(titles.contains("Of those, by a session or a pane: 3"))
        #expect(titles.contains("Bodies of work of any count: 4"))
        #expect(parts.contains("""
        Bodies of work of three agents or more: 3
                              off by  within twice  said/took  took more  in range  above  below  top/bottom      dearer twin
          today's projection    2.00           33%       1.75         0%      100%     0%     0%         9.0  0.17 of 3 pairs
          usual agents          2.00           33%       1.75         0%       67%     0%    33%         4.0  0.17 of 3 pairs
          the engine            2.00           33%       1.68        33%       67%     0%    33%         4.0  0.17 of 3 pairs
        """))
        #expect(parts[0].contains("so the 0.8 by which the engine corrects such a size is not scored here"))
    }

    /// Work is said from the thirty days before it, which are 43,200 minutes. Ten dear agents that ended a minute before that change
    /// nothing. When they ended a minute later, the usual agent is one of twenty, and dearer.
    @Test func `the score says no work from what ended more than thirty days before it`() {
        func score(dear end: Double?) -> String {
            var world = EstimateWorld()
            if let end { for place in 0..<10 { world.rows.append(EstimateWorld.sonnet("dear\(place)", 100, endedAt: end)) } }
            world.usualSonnet()
            world.body("a", at: -20_000, taking: [0.5, 0.5, 0.5])
            return EstimateScore(runs: world.runs, agentRuns: world.rows).text
        }
        #expect(score(dear: -63_201) == score(dear: nil))
        #expect(score(dear: -63_199) != score(dear: nil))
    }

    @Test func `a record with no past work that can be said has no score`() {
        let text = EstimateScore(runs: [], agentRuns: []).text
        #expect(text.contains("Bodies of work of any count: none that the record before it can say."))
    }
}
