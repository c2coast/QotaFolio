import Foundation
import Kit
import Testing

/// What is kept of an estimate, and which runs are the work of which of its lines. Each agent takes units of its own, 1, 2, 4 or 8, so
/// what a line took says who is in it. Times are minutes from the estimate.
@Suite("The work of an estimate")
struct EstimateWorkTests {
    static let opus = #""model": "opus", "effort": "high", "count": {"counted": "#

    static func line(_ id: String, _ count: Int, _ more: String = "") -> String { EstimateWorld.line(id, "\(opus)\(count)}\(more)") }
    static func between(_ id: String, _ low: Int, _ high: Int) -> String {
        EstimateWorld.line(id, #""model": "opus", "effort": "high", "count": {"between": [\#(low), \#(high)], "why": "not known"}"#)
    }

    /// How many of each line of agents ended with an answer and were heard whole, and what they took.
    struct Came: Equatable, CustomStringConvertible {
        let ended: Int, took: Double
        var description: String { "\(ended) took \(took)" }
    }

    static func came(_ world: EstimateWorld, _ kept: KeptEstimate, at minutes: Double = 600, over: Double? = nil) -> [Came] {
        world.account(kept, at: minutes, over: over).lines.map { Came(ended: $0.ended, took: ($0.took * 1000).rounded() / 1000) }
    }

    // MARK: - What is kept

    /// Every text that a layout can hold is a bird here, and none is in what is kept, nor in what its agents came to. The type that no run on
    /// record has is a bird too. The other is Claude Code's own word.
    @Test func `no word of the layout is kept`() throws {
        var world = EstimateWorld.unlearned()
        world.agents(1, type: "reviewer")
        world.files = ["/w/heron.md": .file(bytes: 40_000), "/w/egret.md": .file(bytes: 400)]
        let layout = try Takeoff(json: Data(#"""
        {"name": "kestrel", "source": ["/w/osprey"], "leftOut": ["plover"], "lines": [
          {"id": "bittern", "does": "curlew", "quote": "dunlin", "agents": {"model": "opus", "effort": "high", "count": {"assumed": 2, "why": "godwit"}, "type": "jackdaw",
            "briefs": [{"text": "lapwing"}, {"path": "/w/egret.md"}], "carries": ["/w/heron.md"], "reads": ["/w/egret.md"], "size": {"assumed": 1.4, "why": "merlin"}}},
          {"id": "nightjar", "does": "oriole", "agents": {"model": "session", "effort": "session", "count": {"between": [0, 3], "why": "pipit"}, "type": "reviewer", "after": "bittern"}},
          {"id": "redshank", "does": "siskin", "agents": {"model": "opus", "effort": "high", "count": {"stated": 1}, "again": "bittern"}},
          {"id": "turnstone", "does": "whimbrel", "session": {"size": {"assumed": 2, "why": "wryneck"}, "brief": {"text": "yellowhammer"}, "reads": ["/w/heron.md"]}}]}
        """#.utf8))
        let kept = world.kept(layout)
        world.launch("one", taking: 1, at: 1, type: "reviewer")
        var said = ""
        dump(kept, to: &said)
        dump(world.account(kept, at: 60), to: &said)
        for word in ["kestrel", "osprey", "plover", "bittern", "curlew", "dunlin", "godwit", "jackdaw", "lapwing", "egret", "heron", "merlin", "nightjar", "oriole", "pipit",
                     "redshank", "siskin", "turnstone", "whimbrel", "wryneck", "yellowhammer", "/w/"] {
            #expect(!said.contains(word), "\(word) is kept")
        }
        #expect(kept.lines.map { $0.agents?.type } == [nil, "reviewer", nil, nil, nil])
        #expect(kept.lines[1].agents?.family == .opus && kept.lines[1].agents?.effort == .high)
        #expect(kept.lines[2].agents?.again == 0 && kept.lines[1].agents.map { [$0.lowest, $0.highest] } == [0, 3])
        #expect(kept.lines[1].agents?.isKnown == false && kept.lines[2].agents?.isKnown == true)
        #expect(kept.lines[3].who == .ownWork && kept.lines[4].who == .ownTurns)
    }

    /// An agent of size 4 is counted as 3.2. It makes 80 requests, so 10,000 tokens to carry are 0.05 written and 79 × 0.002 read again: 0.208, and
    /// 0.1664 at 0.8. It came to 2.4 usual agents: 2.4 × 0.8036 + 0.1664 = 2.09504. Its size and what it came to are by one measure.
    @Test func `what an agent of a written size came to`() throws {
        var world = EstimateWorld.unlearned()
        world.files["/w/shared.md"] = .file(bytes: 40_000)
        let kept = try world.kept(EstimateWorld.layout(Self.line("builders", 2, #", "carries": ["/w/shared.md"]"# + EstimateWorld.size(4))))
        world.launch("one", taking: 2.09504, at: 1)
        world.launch("two", taking: 2.09504, at: 1)
        let line = try #require(world.account(kept, at: 60).lines.first)
        #expect(line.size == 4 && line.ended == 2 && line.level == 1 && line.isToldApart)
        for (value, by) in [(line.countedAs, 3.2), (line.usual, 0.8036), (line.beside, 0.1664), (line.took, 4.19008)] { #expect(isNear(try #require(value), by)) }
        #expect(isNear(try #require(line.cameTo), 2.4))
        #expect(isNear(try #require(kept.lines[0].one?[.opus]), 3.2 * 0.8036 + 0.1664))
        #expect(abs(kept.ends.lowerBound - 0.317) < 0.001 && abs(kept.ends.upperBound - 3.46) < 0.005)
        #expect(kept.lines[1].requests == 8)
    }

    /// Past bodies took a half, so a usual agent is 0.4018, and one that took 0.8036 came to two of them. No level is on a pane.
    @Test func `what an agent came to is over the usual agent at the level`() throws {
        var world = PastBodiesTests.half
        world.agents(5, taking: 12, kind: .pane)
        let kept = try world.kept(EstimateWorld.layout(Self.line("builders", 1), Self.line("lead", 1, #", "kind": "pane""#)))
        world.launch("one", taking: 0.8036, at: 1)
        world.launch("two", taking: 24, at: 1, kind: .pane)
        let lines = world.account(kept, at: 120).lines
        #expect(isNear(lines[0].level, 0.5) && lines[1].level == 1)
        for line in lines { #expect(isNear(try #require(line.cameTo), 2)) }
    }

    /// The worked account of `EstimateReadingTests`: 8.45 units where 6.8948 were said. The last agent ended at 61, so at 70 it is not over. Scouts that never ran stay in what
    /// was said: 2 × 0.8036 / 3.24 for two at low, two steps under high, and with nine agents the session's part is 1.3192. Work of the session's own is on neither side,
    /// 6.336 units here, nor are its own turns when no turn of it is on record.
    @Test func `what an estimate says to the next ones when its work has ended`() throws {
        let before = EstimateWorld.unlearned(), world = EstimateReadingTests.ended(), usual = try before.kept(EstimateWorld.layout(EstimateWorld.builders()))
        let ended = try #require(world.account(usual, at: 78).ended)
        #expect(isNear(ended.said, 6.8948) && isNear(ended.took, 8.45) && ended.ends == usual.ends && ended.endedAt == EstimateWorld.time(61))
        #expect(world.account(usual, at: 70).ended == nil)
        let scouts = EstimateWorld.line("scouts", #""model": "opus", "effort": "low", "count": {"counted": 2}"#)
        let more = try #require(try world.account(before.kept(EstimateWorld.layout(EstimateWorld.builders(), scouts, ComparisonTests.drawnHere)), at: 78).ended)
        #expect(isNear(more.said, 5.6252 + 1.6072 / 3.24 + 1.3192) && isNear(more.took, 8.45))
        var silent = world
        silent.runs.removeAll { $0.agent == "c" }
        let without = try #require(silent.account(usual, at: 78).ended)
        #expect(isNear(without.said, 5.6252) && isNear(without.took, 7.05))
    }

    /// One runs, or none was launched, or no line has a figure.
    @Test func `an estimate whose agents still run, one that launched nothing and one that said nothing teach nothing`() throws {
        let kept = try EstimateWorld.unlearned().kept(EstimateWorld.layout(EstimateWorld.builders()))
        #expect(EstimateReadingTests.begun().account(kept, at: 29).ended == nil)
        #expect(EstimateWorld.unlearned().account(kept, at: 600).ended == nil)
        var empty = EstimateWorld()
        let unsaid = try empty.kept(EstimateWorld.layout(EstimateWorld.builders()))
        empty.launch("one", taking: 1, at: 1)
        #expect(empty.account(unsaid, at: 600).ended == nil)
    }

    // MARK: - Which line

    @Test func `by the kind, the type, the model and the effort`() throws {
        var world = EstimateWorld.unlearned()
        world.agents(1, type: "reviewer")
        let kept = try world.kept(EstimateWorld.layout(
            Self.line("any", 2), Self.line("typed", 1, #", "type": "reviewer""#), Self.line("script", 1, #", "kind": "workflow""#), Self.line("lead", 1, #", "kind": "pane""#),
            EstimateWorld.line("low", #""model": "opus", "effort": "low", "count": {"counted": 1}"#), EstimateWorld.line("sonnet", #""model": "sonnet", "effort": "high", "count": {"counted": 1}"#),
            Self.line("unheard of", 1, #", "type": "a type of nobody's""#)))
        // The typed one takes its own first, and what is over goes to the lines without a type. A teammate is an agent of the session's process.
        world.launch("a", taking: 1, at: 1, type: "reviewer")
        world.launch("b", taking: 2, at: 2, type: "reviewer")
        world.launch("c1", taking: 4, at: 3, kind: .teammate)
        world.launch("d", taking: 8, at: 4)
        world.launch("e", taking: 16, at: 5, kind: .workflow)
        world.launch("f", taking: 32, at: 5, kind: .pane)
        world.launch("g", taking: 64, at: 5, "claude-opus-5-6", "low")
        world.launch("h", taking: 128, at: 5, "claude-sonnet-5-6")
        // These fit none: another effort, and one too many.
        world.launch("i", taking: 256, at: 6, "claude-opus-5-6", "max")
        world.launch("j", taking: 512, at: 6)
        #expect(Self.came(world, kept) == [
            Came(ended: 2, took: 6), Came(ended: 1, took: 1), Came(ended: 1, took: 16), Came(ended: 1, took: 32), Came(ended: 1, took: 64), Came(ended: 1, took: 128), Came(ended: 1, took: 8),
        ])
    }

    /// Helpers are launched by builders. One that the session launches is a third builder and no helper, and so are the helper of another session's
    /// agent and what a helper launches.
    @Test func `by who launched them`() throws {
        var world = EstimateWorld.unlearned()
        let kept = try world.kept(EstimateWorld.layout(Self.line("builders", 2), Self.line("helpers", 3, #", "to": "builders""#)))
        world.launch("one", taking: 1, at: 1, minutes: 20)
        world.launch("helper", taking: 2, at: 2, by: "one")
        world.launch("two", taking: 4, at: 3, minutes: 20)
        world.launch("three", taking: 8, at: 4)
        world.launch("deeper", taking: 16, at: 5, by: "helper")
        world.launch("elsewhere", taking: 32, at: 5, by: "a0-of-another")
        #expect(Self.came(world, kept) == [Came(ended: 2, took: 5), Came(ended: 1, took: 2)])
        // What began before the estimate is none of its work.
        world.launch("before", taking: 64, at: -1)
        #expect(Self.came(world, kept) == [Came(ended: 2, took: 5), Came(ended: 1, took: 2)])
    }

    /// Two lines that the same agents fit. The first is below its lowest number until one is in it, then the second is, and then both have room
    /// to their highest.
    @Test func `in the order they began, and below the lowest number first`() throws {
        var world = EstimateWorld.unlearned()
        let kept = try world.kept(EstimateWorld.layout(Self.between("builders", 1, 3), Self.line("checkers", 1)))
        for (place, units) in [1.0, 2, 4, 8, 16].enumerated() { world.launch("n\(place)", taking: units, at: Double(place + 1)) }
        #expect(Self.came(world, kept) == [Came(ended: 3, took: 13), Came(ended: 1, took: 2)])
        #expect(world.account(kept, at: 600).lines.map(\.isToldApart) == [false, false])
    }

    @Test func `messages go to the line that sends work back, up to its number`() throws {
        var world = EstimateWorld.unlearned()
        let back = EstimateWorld.line("sent back", #""model": "opus", "effort": "high", "count": {"stated": 2}, "again": "builders""#)
        let kept = try world.kept(EstimateWorld.layout(Self.line("builders", 1), EstimateWorld.line("low", #""model": "opus", "effort": "low", "count": {"counted": 1}"#), back))
        world.launch("one", taking: 1, at: 1)
        world.launch("two", taking: 2, at: 1, "claude-opus-5-6", "low")
        // Hours later it is still of the work. A message to an agent of the other line goes back to no builder.
        world.ask("one", taking: 4, at: 300)
        world.ask("two", taking: 8, at: 310)
        world.ask("one", taking: 16, at: 320)
        world.ask("one", taking: 32, at: 330)
        #expect(Self.came(world, kept) == [Came(ended: 1, took: 1), Came(ended: 1, took: 2), Came(ended: 2, took: 20)])
    }

    /// The first was stopped and takes no place, so the one launched in its stead has one. A third has none.
    @Test func `an agent that was stopped and launched again`() throws {
        var world = EstimateWorld.unlearned()
        let kept = try world.kept(EstimateWorld.layout(Self.line("builders", 1)))
        world.launch("one", taking: 1, at: 1, outcome: .aborted)
        world.launch("two", taking: 2, at: 7)
        world.launch("three", taking: 4, at: 8)
        #expect(Self.came(world, kept) == [Came(ended: 1, took: 2)])
    }

    /// A lead of one type and three helpers of none: all four are of that type, so any of them can be the lead. Panes fit neither line.
    @Test func `a line without a type is alike with one that has it`() throws {
        var world = EstimateWorld.unlearned()
        world.agents(1, type: "reviewer")
        let kept = try world.kept(EstimateWorld.layout(Self.line("lead", 1, #", "type": "reviewer""#), Self.line("helpers", 3), Self.line("panes", 1, #", "kind": "pane""#)))
        for place in 0..<4 { world.launch("n\(place)", taking: 1, at: 1, type: "reviewer") }
        world.launch("pane", taking: 1, at: 1, kind: .pane)
        #expect(world.account(kept, at: 600).lines.map(\.isToldApart) == [false, false, true])
    }

    /// A pane is one piece with all its turns, 5 and 7, and has ended an hour after the last of them.
    @Test(arguments: [(72.0, 0, 0.0), (74, 1, 12)])
    func `a pane`(at minutes: Double, ended: Int, took: Double) throws {
        var world = EstimateWorld.unlearned()
        let kept = try world.kept(EstimateWorld.layout(Self.line("lead", 1, #", "kind": "pane""#)))
        world.launch("one", taking: 5, at: 1, kind: .pane)
        world.ask("one", taking: 7, at: 11)
        #expect(Self.came(world, kept, at: minutes) == [Came(ended: ended, took: took)])
    }

    /// One that was not heard from its start took more than is known, so it says nothing of what an agent takes. It has its place all the same.
    @Test func `an agent that was heard only in part teaches nothing`() throws {
        var world = EstimateWorld.unlearned()
        let kept = try world.kept(EstimateWorld.layout(Self.line("builders", 2)))
        world.launch("one", taking: 1, at: 1, isWhole: false)
        world.launch("two", taking: 2, at: 2)
        world.launch("three", taking: 4, at: 3)
        #expect(Self.came(world, kept) == [Came(ended: 1, took: 2)])
    }

    // MARK: - Where the work ends

    /// Two rows of the account: what ran in no part, and whether anything was taken as other work.
    static func outside(_ world: EstimateWorld, _ layout: Takeoff, over: Double, at minutes: Double = 6000) -> (inNoPart: String?, isOther: Bool) {
        let said = EstimateReadingTests.said(world, layout, at: minutes, over: over)
        return (said.first { $0.hasPrefix("In no part ") }, said.contains { $0.contains("taken as other work") })
    }

    /// The first builder ends at 6. The lead writes to it until 22, and at 24 launches the second, which the line is short of, and a look round that no line
    /// has. Both are of the work: the builders took 1 and 2, and the look is in no part.
    @Test func `a round of messages holds the pause`() throws {
        var world = EstimateWorld.unlearned()
        let layout = try EstimateWorld.layout(Self.line("builders", 2)), kept = world.kept(layout)
        world.launch("one", taking: 1, at: 1)
        for start in [7.0, 13, 19] { world.ask("one", taking: 1, at: start, minutes: 3) }
        world.launch("two", taking: 2, at: 24)
        world.launch("look", taking: 4, at: 24, "claude-opus-5-6", "max")
        #expect(Self.came(world, kept) == [Came(ended: 2, took: 3)])
        let outside = Self.outside(world, layout, over: 40)
        #expect(outside.inNoPart?.contains("1 Opus agent at max") == true && !outside.isOther)
    }

    /// The builder ends at 6, and at 50 it is written to for two minutes. From 52 the hour runs to 112. A repair at 111 is of the work, and one at 113 is not.
    @Test(arguments: [(111.0, true), (113, false)])
    func `the hour runs from the end of what a message asked`(at start: Double, isOfTheWork: Bool) throws {
        var world = EstimateWorld.unlearned()
        let layout = try EstimateWorld.layout(Self.line("builders", 1))
        world.launch("one", taking: 1, at: 1)
        world.ask("one", taking: 1, at: 50)
        world.launch("repair", taking: 4, at: start, "claude-opus-5-6", "max")
        let outside = Self.outside(world, layout, over: 5000)
        #expect((outside.inNoPart?.contains("1 Opus agent at max") ?? false) == isOfTheWork && outside.isOther != isOfTheWork)
    }

    /// The first builder ends at 6. What comes 59 minutes later is of the work either way. After 61 minutes the second builder is, which the line is short of, and
    /// the repair, which no line has, is other work.
    @Test(arguments: [65.0, 67])
    func `after an hour only what a line is short of is of the work`(at start: Double) throws {
        var world = EstimateWorld.unlearned()
        let layout = try EstimateWorld.layout(Self.line("builders", 2)), kept = world.kept(layout)
        world.launch("one", taking: 1, at: 1)
        world.launch("repair", taking: 4, at: start, "claude-opus-5-6", "max")
        world.launch("two", taking: 2, at: start)
        #expect(Self.came(world, kept) == [Came(ended: 2, took: 3)])
        let outside = Self.outside(world, layout, over: 5000)
        #expect((outside.inNoPart != nil) == (start == 65) && outside.isOther == (start == 67))
        // The line is full, and an hour on a third is other work too.
        world.launch("three", taking: 8, at: 140)
        #expect(Self.came(world, kept) == [Came(ended: 2, took: 3)])
    }

    /// From 0 to 4 fixers. The one that begins 59 minutes after the last end has a place, and one that begins 61 minutes after it does not:
    /// the number has closed.
    @Test(arguments: [(65.0, 2), (67, 1)])
    func `a number that was not known closes with the pause`(at start: Double, ended: Int) throws {
        var world = EstimateWorld.unlearned()
        let kept = try world.kept(EstimateWorld.layout(Self.between("fixers", 0, 4)))
        world.launch("one", taking: 1, at: 1)
        world.launch("two", taking: 2, at: start)
        #expect(Self.came(world, kept).map(\.ended) == [ended])
    }

    /// He reads the estimate, talks for an hour and more and says go. Every agent has its place, up to the highest number. A look round in the first minute
    /// is no start of the plan. What fits no line by then is other work.
    @Test(arguments: [(3, 14, 14), (0, 4, 4)], [false, true])
    func `nothing closes before an agent of a line has begun`(count: (low: Int, high: Int, launched: Int), looksFirst: Bool) throws {
        var world = EstimateWorld.unlearned()
        let kept = try world.kept(EstimateWorld.layout(Self.between("builders", count.low, count.high)))
        if looksFirst { world.launch("look", taking: 64, at: 1, minutes: 1, "claude-haiku-5-5", "low") }
        world.launch("other", taking: 32, at: 72.5, "claude-opus-5-6", "max")
        for place in 0..<count.launched { world.launch("n\(place)", taking: 1, at: 73) }
        #expect(Self.came(world, kept) == [Came(ended: count.launched, took: Double(count.launched))])
    }

    /// A lead's pane has its last turn at 6 and is over at 66, and so is an agent that never said its end. A fixer at 125 is within an hour of that, and one at 127
    /// is not. It is so while the first may still run, and hours later.
    @Test(arguments: [Run.Kind.pane, .subagent], [(125.0, 1), (127, 0)])
    func `the hour runs from when a piece is over, whenever it is asked`(kind: Run.Kind, fixer: (at: Double, ended: Int)) throws {
        var world = EstimateWorld.unlearned()
        let first = EstimateWorld.line("lead", #""model": "opus", "effort": "low", "count": {"counted": 1}"# + (kind == .pane ? #", "kind": "pane""# : ""))
        let kept = try world.kept(EstimateWorld.layout(first, Self.between("fixers", 0, 4)))
        world.launch("lead", taking: 1, at: 1, "claude-opus-5-6", "low", kind: kind, outcome: kind == .pane ? .answer : nil)
        world.launch("fixer", taking: 2, at: fixer.at)
        for minutes in [fixer.at + 5, 600] { #expect(Self.came(world, kept, at: minutes).last?.ended == fixer.ended) }
    }

    /// The first runs from 1 to 91. What goes out at 85 is of the work, though nothing had begun for over an hour.
    @Test func `the hour does not run while an agent does`() throws {
        var world = EstimateWorld.unlearned()
        let kept = try world.kept(EstimateWorld.layout(Self.between("fixers", 0, 4)))
        world.launch("one", taking: 1, at: 1, minutes: 90)
        world.launch("two", taking: 2, at: 85)
        #expect(Self.came(world, kept) == [Came(ended: 2, took: 3)])
    }

    /// Three days are 4,320 minutes. The first builder ends at 6, so at 4,325 the second still comes to the line that is short of it, and what the first is
    /// asked is of the work. At 4,327 neither is. It is so too when nothing had begun, from the estimate on.
    @Test(arguments: [(4325.0, true), (4327, false)])
    func `after three quiet days nothing is of the work`(at start: Double, isOfTheWork: Bool) throws {
        var world = EstimateWorld.unlearned()
        let back = EstimateWorld.line("sent back", #""model": "opus", "effort": "high", "count": {"stated": 1}, "again": "builders""#)
        let kept = try world.kept(EstimateWorld.layout(Self.line("builders", 2), back)), before = world
        world.launch("one", taking: 1, at: 1)
        var asked = world
        asked.ask("one", taking: 4, at: start)
        world.launch("two", taking: 2, at: start)
        #expect(Self.came(world, kept, at: 5000).map(\.ended) == [isOfTheWork ? 2 : 1, 0])
        #expect(Self.came(asked, kept, at: 5000).map(\.ended) == [1, isOfTheWork ? 1 : 0])
        var late = before
        late.launch("one", taking: 1, at: start - 6)
        #expect(Self.came(late, kept, at: 5000).map(\.ended) == [isOfTheWork ? 1 : 0, 0])
    }

    // MARK: - The word that it is over

    /// The word comes at 30. What the session launches at 29 is of the work, and at 31 neither that nor a message is. An agent that one of the work launches is:
    /// that one still runs.
    @Test(arguments: [(29.0, [Came(ended: 2, took: 9), Came(ended: 1, took: 4)]), (31.0, [Came(ended: 1, took: 1), Came(ended: 0, took: 0)])] as [(Double, [Came])])
    func `nothing that the session launches or asks after the word is of the work`(at start: Double, expected: [Came]) throws {
        var world = EstimateWorld.unlearned()
        let back = EstimateWorld.line("sent back", #""model": "opus", "effort": "high", "count": {"stated": 1}, "again": "builders""#)
        let layout = try EstimateWorld.layout(Self.line("builders", 2), back), kept = world.kept(layout)
        world.launch("one", taking: 1, at: 1, minutes: 5)
        world.ask("one", taking: 4, at: start)
        world.launch("two", taking: 8, at: start)
        #expect(Self.came(world, kept, over: 30) == expected)
        #expect(!Self.outside(world, layout, over: 30).isOther)
        world.launch("three", taking: 16, at: 2, minutes: 60, "claude-opus-5-6", "max")
        world.launch("helper", taking: 32, at: 40, by: "three")
        #expect(EstimateReadingTests.said(world, layout, at: 100, over: 30).contains { $0.hasPrefix("Beside it, agents that these agents launched took 6%") })
    }

    /// A pane takes 5 at 1, 7 at 11 and 9 at 40. With the word at 30 it is 12, and it has ended with its turn at 11: nothing more of it can come. Without
    /// the word it is one piece with all its turns, and is over an hour after the last.
    @Test func `a pane's turns after the word are not of the work`() throws {
        var world = EstimateWorld.unlearned()
        let kept = try world.kept(EstimateWorld.layout(Self.line("lead", 1, #", "kind": "pane""#)))
        world.launch("one", taking: 5, at: 1, kind: .pane)
        world.ask("one", taking: 7, at: 11)
        #expect(Self.came(world, kept, at: 31) == [Came(ended: 0, took: 0)])
        #expect(Self.came(world, kept, at: 31, over: 30) == [Came(ended: 1, took: 12)])
        world.ask("one", taking: 9, at: 40)
        #expect(Self.came(world, kept, at: 45, over: 30) == [Came(ended: 1, took: 12)])
        #expect(Self.came(world, kept, at: 103) == [Came(ended: 1, took: 21)])
    }
}
