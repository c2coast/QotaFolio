import Foundation
import Kit
import Testing

/// What one agent of a line is sized by. A past agent's units are chosen, so each mean is worked out by hand.
@Suite("The ladder")
struct LadderTests {
    /// One agent of a line of Opus at this effort.
    static func one(_ world: EstimateWorld, _ effort: String = "high", _ more: String = "") throws -> Double? {
        let line = EstimateWorld.line("checkers", #""model": "opus", "effort": "\#(effort)", "count": {"counted": 1}\#(more)"#)
        return try world.estimate(EstimateWorld.layout(line)).sized("checkers").one?.values.reduce(0, +)
    }

    static func expect(_ said: Double?, _ units: Double, _ place: SourceLocation = #_sourceLocation) throws {
        #expect(isNear(try #require(said), units), "\(said ?? 0) is not \(units)", sourceLocation: place)
    }

    // MARK: - An effort with few

    /// Six agents at low of 1 unit, and forty at medium of 3.6. Low is a step under medium: 3.6 / 1.8 = 2, and that weighs as ten
    /// agents: (6 + 10 × 2) / 16 = 1.625. Medium has ten and stands alone. High has none: 3.6 × 1.8 = 6.48, and max is three steps
    /// up, 3.6 × 5.832.
    @Test func `an effort with six agents beside one with forty`() throws {
        var world = EstimateWorld()
        world.agents(6, taking: 1, "low")
        world.agents(40, taking: 3.6, "medium")
        try Self.expect(Self.one(world, "low"), 1.625)
        try Self.expect(Self.one(world, "medium"), 3.6)
        try Self.expect(Self.one(world, "high"), 6.48)
        try Self.expect(Self.one(world, "max"), 20.9952)
    }

    /// Low and high are both a step from medium, and the lower is taken: 1 × 1.8.
    @Test func `of two efforts as near, the lower`() throws {
        var world = EstimateWorld()
        world.agents(10, taking: 5, "high")
        world.agents(10, taking: 1, "low")
        try Self.expect(Self.one(world, "medium"), 1.8)
    }

    /// Four at low and four at high, and no effort has ten. The mean of all eight is 3: at low (4 × 2 + 10 × 3) / 14 = 38/14.
    @Test func `with ten at no effort it leans on the model at every effort`() throws {
        var world = EstimateWorld()
        world.agents(4, taking: 2, "low")
        world.agents(4, taking: 4, "high")
        try Self.expect(Self.one(world, "low"), 38.0 / 14)
    }

    /// Sixty agents, and the first ten took 100 units: the latest fifty took 2.
    @Test func `a mean is over the latest fifty`() throws {
        var world = EstimateWorld()
        world.agents(10, taking: 100)
        world.agents(50, taking: 2)
        try Self.expect(Self.one(world), 2)
    }

    @Test func `four agents say nothing, and five do`() throws {
        var world = EstimateWorld()
        world.agents(4, taking: 1)
        #expect(try Self.one(world) == nil)
        world.agents(1, taking: 6)
        try Self.expect(Self.one(world), 2)
    }

    /// Sixteen agents of no type at 1 unit and four reviewers at 3 are 28/20 = 1.4 at the effort. A reviewer is (12 + 10 × 1.4) / 14.
    @Test func `a type with few leans on the effort`() throws {
        var world = EstimateWorld()
        world.agents(16, taking: 1)
        world.agents(4, taking: 3, type: "reviewer")
        try Self.expect(Self.one(world), 1.4)
        try Self.expect(Self.one(world, "high", #", "type": "reviewer""#), 26.0 / 14)
    }

    // MARK: - Which work counts

    /// Ten agents of 2 units. None of the others moves the mean: one whose launch was stopped, one still at work, a pane, and
    /// what a message asked later. What the notice of its own agent opened belongs to a launch: 2 + 9 more for one of eleven.
    @Test func `an agent counts by its launch, and only when that ended in an answer`() throws {
        var world = EstimateWorld()
        world.agents(10, taking: 2)
        world.turn(.message, taking: 50)
        world.agents(1, taking: 50, outcome: .aborted)
        world.agents(1, taking: 50, outcome: nil)
        world.agents(1, taking: 50, kind: .pane)
        try Self.expect(Self.one(world), 2)
        world.agents(1, taking: 2)
        world.turn(.report, taking: 9)
        world.turn(.message, taking: 50)
        world.turn(.report, taking: 50)
        try Self.expect(Self.one(world), 31.0 / 11)
    }

    /// The older table holds five agents of 4 units, and a sixth, stopped, that `run` holds too, so its row there is not read.
    @Test func `an agent that only the older table holds counts by its dollars`() throws {
        var world = EstimateWorld()
        world.agents(1, taking: 50, outcome: .aborted)
        for place in 0..<5 { world.rows.append(Self.row("b\(place)", 4)) }
        world.rows.append(Self.row(world.runs[0].agent, 50))
        try Self.expect(Self.one(world), 4)
    }

    /// A model with no price in the list has the dollars that Claude Code said, and without them it is no evidence.
    @Test func `an agent of a model with no price yet`() throws {
        var world = EstimateWorld()
        world.agents(6, "claude-opus-9-1")
        #expect(try Self.one(world) == nil)
        for run in world.runs { world.rows.append(Self.row(run.agent, 3)) }
        try Self.expect(Self.one(world), 3)
    }

    static func row(_ agent: String, _ units: Double) -> AgentRun {
        AgentRun(agent: agent, model: "claude-opus-5-6", effort: "high", startedAt: EstimateWorld.time(-500), endedAt: EstimateWorld.time(-490), dollars: units)
    }

    /// Five panes, whose whole lives took 12 units: 5 and, after a person wrote, 7. Another ended a turn half an hour ago, and
    /// may go on. The agents beside them take 1.
    @Test func `a pane is sized by panes alone, over all their turns`() throws {
        var world = EstimateWorld()
        world.agents(10, taking: 1)
        for _ in 0..<5 {
            world.agents(1, taking: 5, kind: .pane)
            world.turn(.person, taking: 7)
        }
        world.runs.append(EstimateWorld.run("late", "late", .pane, .launch, parent: "c", "claude-opus-5-6", "high", type: nil, at: -36, minutes: 6, requests: 9,
                                            context: (20_000, 30_000), tokens: EstimateWorld.units(90), outcome: .answer, session: nil))
        try Self.expect(Self.one(world, "high", #", "kind": "pane""#), 12)
        try Self.expect(Self.one(world), 1)
    }

    /// Five messages: four turns of 1 unit, and one of 1 whose notice opened another of 5. That is 10 for five.
    @Test func `a line that sends work back is sized by what messages asked`() throws {
        var world = EstimateWorld()
        for _ in 0..<5 {
            world.agents(1, taking: 40)
            world.turn(.message, taking: 1)
        }
        world.turn(.report, taking: 5)
        let back = EstimateWorld.line("sent back", #""model": "opus", "effort": "high", "count": {"counted": 3}, "again": "builders""#)
        try Self.expect(try world.estimate(EstimateWorld.layout(EstimateWorld.builders(), back)).units("sent back"), 6)
    }

    /// 100,000 tokens of Haiku read afresh are 0.01. Of requests at 50, 100 and 150 thousand tokens of context the last stands above
    /// the line with half of all the tokens, which count five times: 0.01 × (1 + 4 × 0.5).
    @Test func `Haiku's requests on a tall context cost five times as much`() throws {
        var world = EstimateWorld()
        let tokens = Run.Tokens(input: 100_000, written5m: 0, written1h: 0, read: 0, output: 0)
        world.agents(5, "claude-haiku-5-5", requests: 3, context: (50_000, 150_000), tokens: tokens)
        let line = EstimateWorld.line("checkers", #""model": "haiku", "effort": "high", "count": {"counted": 1}"#)
        try Self.expect(try world.estimate(EstimateWorld.layout(line)).one("checkers"), 0.03)
    }

    // MARK: - Agents of the line itself

    /// A line of size 3 on the worked record is said at 3 × 0.8036 × 0.8 = 1.92864. After one agent of it that took 3 units the next is
    /// nine parts of that and one of what was said: 2.892864. The size is not put on what it took again.
    @Test func `after one agent of the line has ended`() throws {
        var world = EstimateWorld.worked()
        world.runs.append(EstimateWorld.run("ended", "ended", .subagent, .launch, parent: "c", "claude-opus-5-6", "xhigh", type: nil, at: -40, minutes: 6, requests: 20,
                                            context: (20_000, 77_000), tokens: EstimateWorld.units(3), outcome: .answer, session: nil))
        let layout = try EstimateWorld.layout(EstimateWorld.builders(7, #", "size": {"assumed": 3, "why": "three scenes each"}"#))
        try Self.expect(try world.estimate(layout).one("builders"), 1.92864)
        world.ran = ["builders": ["ended"]]
        try Self.expect(try world.estimate(layout).one("builders"), 2.892864)
        #expect(world.said(layout).contains { $0.hasPrefix("1 of them has ended, and each is taken from that one, about 0.58%, leaning a little on your usual Opus agent at high.") })
    }
}
