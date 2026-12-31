import Foundation
import Kit
import Testing

/// An estimate asked for again while its work runs, and when the work has ended, on `EstimateWorld`'s record with nothing learned: a usual
/// Opus agent at high is 0.8036 units, a point of Personal's week 5, and seven builders with the session's own turns 5.6252 + 1.2696 =
/// 6.8948 units. Times are minutes from the estimate, which was made at 14:02.
@Suite("An estimate read again")
struct EstimateReadingTests {
    typealias Work = EstimateWorkTests

    /// What the estimate says at a later moment. A minute before it, 6 of the week were used.
    static func text(_ world: EstimateWorld, _ kept: KeptEstimate, _ layout: Takeoff?, at minutes: Double, over: Double? = nil) -> String {
        var world = world
        world.readings[0].append(SentReading(account: world.accounts[0].id, at: EstimateWorld.time(minutes - 1), limits: [.init(kind: .week, used: 6, resets: EstimateWorld.friday)]))
        return EstimateReadingText.text(kept, layout: layout, runs: world.runs, record: world.record, ended: world.ended, overAt: over.map(EstimateWorld.time), on: world.shown(at: EstimateWorld.time(minutes)))
    }

    static func said(_ world: EstimateWorld, _ layout: Takeoff, from before: EstimateWorld = .unlearned(), at minutes: Double, over: Double? = nil) -> [String] {
        text(world, before.kept(layout), layout, at: minutes, over: over).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    // MARK: - While it runs

    /// Three of seven ended with 1.0, 1.2 and 0.8 units, and one runs at 0.3.
    static func begun() -> EstimateWorld {
        var world = EstimateWorld.unlearned()
        for (place, units) in [1.0, 1.2, 0.8].enumerated() { world.launch("n\(place)", taking: units, at: 2, minutes: 22) }
        world.launch("n3", taking: 0.3, at: 20, minutes: 8, outcome: nil)
        return world
    }

    /// One more agent is (3 + 0.8036 / 9) / (3 + 1/9) = 0.99299 units. The builders are 3 + 4 × 0.99299 = 6.9719, 1.394 percent, and the whole with
    /// the session's 1.2696 is 8.2415, 1.648. What has not ended is 5.2415, so the whole runs from 3 + 1.6615 = 4.6615 to 3 + 18.133 = 21.133: 0.932
    /// to 4.227. 3.3 are spent, 0.66, and what is left is 4.9415, 0.988, from 1.3615 to 17.833: 0.272 to 3.567. One took 0.2 percent, where
    /// 0.1607 was said.
    @Test func `the worked case, whole`() throws {
        let layout = try EstimateWorld.layout(EstimateWorld.builders())
        #expect(Self.text(Self.begun(), EstimateWorld.unlearned().kept(layout), layout, at: 29) == """
        QotaFolio's estimate of Mon 28 Dec 14:02 (Europe/London), as it stands at 14:31: seven stories. 3 of 7 agents have ended, and 1 runs.

        Personal (Claude), this session's account, read 1 min ago
          Weekly, what is left of it takes about 1% (0.3 to 4%). 94% is left until Fri 13:00, so it fits.

        Where it stands, on Personal's week: about 1.6% in all (0.9 to 4%), where 1.4% was estimated. Its agents have taken 0.7% so far.
          1. builders, 7 Opus agents at high: 1.4%, where 1.1% was estimated.
             3 have ended and took about 0.2% each, where about 0.16% was said. The one that runs and the 3 to come are taken from those.
          2. This session's own turns: 0.3%, as estimated. They are counted when the work has ended.

        The range of what has not ended is from 0.3 to 3.5 times its likely figure, which is meant as its middle. Much of that width is what a layout leaves out or guesses: agents that no part has, a number not known, a part that never runs. That is a fixed start, because none of your estimates can be held against its work yet. The rest of the width is how far usual agents miss, taken as half to twice, because no past body of work of yours of three agents or more can be held against earlier work yet.
        Percents are at the rate each account has lately counted such work.
        """)
    }

    /// Without the layout a part has its number and who works in it, and the work has no name. A layout that is not this estimate's gives neither.
    @Test func `with no layout handed in, by number`() throws {
        let kept = try EstimateWorld.unlearned().kept(EstimateWorld.layout(EstimateWorld.builders()))
        let said = Self.text(Self.begun(), kept, nil, at: 29)
        #expect(said.hasPrefix("QotaFolio's estimate of Mon 28 Dec 14:02 (Europe/London), as it stands at 14:31. 3 of 7 agents have ended, and 1 runs."))
        #expect(said.contains("\n  1. 7 Opus agents at high: 1.4%, where 1.1% was estimated.\n"))
        let other = Self.text(Self.begun(), kept, try EstimateWorld.layout(EstimateWorld.builders(8)), at: 29)
        #expect(other == said + "\nThe layout handed in is not the one that this estimate was made from, so its parts go by number.")
    }

    /// One of size 3 is said at 3 × 0.8036 × 0.8 = 1.92864, and seven at 13.5005 units, 2.7 percent. After one that took 3 units the next is nine parts of that
    /// and one of what was said, 2.892864, and all are 3 + 6 × 2.892864 = 20.3572: 4.07. The size is not put on what it took again.
    @Test func `after one agent has ended it is nine to one`() throws {
        var world = EstimateWorld.unlearned()
        world.launch("one", taking: 3, at: 1)
        let said = try Self.said(world, EstimateWorld.layout(EstimateWorld.builders(7, EstimateWorld.size(3))), at: 10)
        #expect(said.contains("1. builders, 7 Opus agents at high: 4%, where 2.7% was estimated."))
        #expect(said.contains("1 has ended and took about 0.6%, where about 0.39% was said. The 6 to come are taken from that one."))
    }

    /// Two run, one at 2 units and one at 0.1. The first has passed the 0.8036 that was said and counts as the 2 it took, the other as 0.8036: 0.561 percent.
    @Test func `one that runs counts as no less than it has taken`() throws {
        var world = EstimateWorld.unlearned()
        world.launch("one", taking: 2, at: 1, minutes: 20, outcome: nil)
        world.launch("two", taking: 0.1, at: 1, minutes: 20, outcome: nil)
        let said = try Self.said(world, EstimateWorld.layout(EstimateWorld.builders(2)), at: 25)
        #expect(said.contains("1. builders, 2 Opus agents at high: 0.6%, where 0.3% was estimated."))
        #expect(said.contains("2 run and have taken about 0.42% together so far."))
        #expect(said[0].hasSuffix("None of 2 agents has ended, and 2 run."))
    }

    /// From 0 to 10 fixers, 5 at the middle: 4.018 units, 0.8 percent. Three began and took a unit each, so 3 to 10 are left open and 6.5 is their middle: 3 +
    /// 3.5 × 0.99299 = 6.4755, 1.295. An hour after the last end, at 6, the number is three: 0.6.
    @Test func `a number not known yet stays open until a quiet hour`() throws {
        var world = EstimateWorld.unlearned()
        for place in 0..<3 { world.launch("n\(place)", taking: 1, at: 1, minutes: 5) }
        let checker = EstimateWorld.line("checker", #""model": "opus", "effort": "xhigh", "count": {"counted": 1}"#)
        let layout = try EstimateWorld.layout(Work.between("fixers", 0, 10), checker), open = Self.said(world, layout, at: 10)
        #expect(open[0].hasSuffix("3 of 4 to 11 agents have ended, and none runs."))
        #expect(open.contains("1. fixers, 0 to 10 Opus agents at high: 1.3%, where 0.8% was estimated."))
        #expect(open.contains("3 have ended and took about 0.2% each, where about 0.16% was said. Up to 7 that may still come are taken from those."))
        #expect(open.contains { $0.hasPrefix("The range of what has not ended is from 0.3 to 3.5 times its likely figure, which is meant as its middle. The range is wider where a number is not known yet.") })
        // The checker is still to come, so the work goes on after the pause.
        let closed = Self.said(world, layout, at: 67)
        #expect(closed.contains("1. fixers, 0 to 10 Opus agents at high: 0.6%, where 0.8% was estimated."))
        #expect(closed.contains("Nothing has run since 14:08, and part 2 is still to come."))
        #expect(closed.contains("A part where no agent has ended stands as it was estimated."))
    }

    /// What the session does itself is in every figure from the first reading on: 6.336 units and the checker's part, 7.3071, 1.461 percent.
    @Test func `the session's own work stands as it was estimated`() throws {
        let said = try Self.said(.unlearned(), EstimateWorld.layout(ComparisonTests.drawnHere, ComparisonTests.checker), at: 5)
        #expect(said[0].hasSuffix("Its one agent has not ended."))
        #expect(said.contains("Weekly, what is left of it takes about 1.5% (0.5 to 5%). 94% is left until Fri 13:00, so it fits."))
        #expect(said.contains("Where it stands, on Personal's week: about 1.5% in all (0.5 to 5%), where 1.5% was estimated. Its agents have taken nothing so far."))
        #expect(said.contains("1. drawn here, this session: 1.3%, as estimated: what this session has done so far is not told apart."))
        #expect(said.contains("None of its agents has begun, and part 2 is still to come."))
    }

    /// Ten agents took 8.036 units and were asked for 1.0045 later: an eighth. Eight builders are 6.4288 and 0.8036 later. One ended with 2 units, so one more
    /// is (2 + 0.08929) / (10/9) = 1.88036, all are 15.1625, and an eighth of that is 1.89532: 0.379 percent. It took 0.5 of it, and 3 are over it.
    @Test(arguments: [(0.5, "0.4%", "0.1%"), (3, "0.6%", "0.6%")])
    func `what agents are asked later follows what their lines come to, and is never under what it took`(taking: Double, total: String, sofar: String) throws {
        var world = EstimateWorld()
        for asked in 0..<10 {
            world.agents(1)
            if asked < 5 { world.turn(.message, taking: 0.2009) }
        }
        world.account("Personal")
        let layout = try EstimateWorld.layout(EstimateWorld.builders(8)), before = world
        world.launch("one", taking: 2, at: 1)
        world.ask("one", taking: taking, at: 7)
        let said = Self.said(world, layout, from: before, at: 12)
        #expect(said.contains("2. What agents are asked later: \(total), where 0.2% was estimated."))
        #expect(said.contains("1 message took \(sofar) so far."))
    }

    /// A builder that was stopped, one whose end nobody heard, and one heard from its middle. Each is counted as far as it is known, and what it took says nothing
    /// of the next. The stopped one takes no place, so five of seven are to come at what was said.
    @Test func `agents that ended in no answer, and one heard in part`() throws {
        var world = EstimateWorld.unlearned()
        world.launch("stopped", taking: 0.5, at: 1, outcome: .aborted)
        world.launch("unheard", taking: 0.5, at: 1, outcome: nil)
        world.launch("in part", taking: 0.5, at: 1, isWhole: false)
        let said = try Self.said(world, EstimateWorld.layout(EstimateWorld.builders()), at: 70)
        // 1.5 + 5 × 0.8036 = 5.518 units, 1.104 percent.
        #expect(said.contains("1. builders, 7 Opus agents at high: 1.1%, where 1.1% was estimated."))
        #expect(said.contains("1 was stopped or failed, and what it took is counted here. The end of 1 was not heard, so it is counted as far as it was heard."
            + " One of them was heard only in part, so it took more than is counted here."))
    }

    /// Two lines that the same agents fit, a repair that no line has, a helper of a builder's, and a message to an agent from before.
    @Test func `what is of no part, and parts that are alike`() throws {
        var world = EstimateWorld.unlearned()
        world.launch("one", taking: 1, at: 1, minutes: 20)
        world.launch("two", taking: 1, at: 1, minutes: 20)
        world.launch("repair", taking: 0.5, at: 2, "claude-opus-5-6", "max", type: "Explore")
        world.launch("helper", taking: 0.5, at: 3, by: "one")
        world.ask("a0", taking: 0.5, at: 4)
        let said = try Self.said(world, EstimateWorld.layout(EstimateWorld.builders(1), Work.line("checkers", 2)), at: 25)
        #expect(said.contains("4. In no part: 0.3%. 1 Opus agent at max, of type Explore, 1 Opus agent at high that an agent launched, and 1 message to agents from before the estimate, which the estimate did not count."))
        #expect(said.contains("Parts 1 and 3 are alike in model, effort and type, so which agent was of which is taken from the order they began."))
    }

    /// A line without a type fits the agents of both that have one, and those two do not fit each other's.
    @Test func `only lines that are alike are named together`() throws {
        var before = EstimateWorld.unlearned()
        before.agents(1, type: "reviewer")
        before.agents(1, type: "Explore")
        var world = before
        for (place, type) in ["reviewer", "Explore", nil].enumerated() { world.launch("n\(place)", taking: 1, at: 1, minutes: 20, type: type) }
        // By what was said the largest is part 1: three without a type, then two of one and one of the other. The session's own turns are 1.2448 for six, part 3.
        let layout = try EstimateWorld.layout(Work.line("any", 3), Work.line("reviewers", 2, #", "type": "reviewer""#), Work.line("lookers", 1, #", "type": "Explore""#))
        let alike = Self.said(world, layout, from: before, at: 25).filter { $0.contains(" are alike ") }
        #expect(alike == ["1 and 2", "1 and 4"].map { "Parts \($0) are alike in model, effort and type, so which agent was of which is taken from the order they began." })
    }

    /// 3 to 14 are 8.5 at the middle, 6.8306 units: 1.366 percent. An hour and a minute of talk change nothing of it, nor do they end a work of 0 to 4, 2 at the middle:
    /// 1.6072, 0.321.
    @Test(arguments: [(3, 14, "1.4%"), (0, 4, "0.3%")])
    func `a talk before anything has begun leaves the estimate as it was`(low: Int, high: Int, said: String) throws {
        let reading = try Self.said(.unlearned(), EstimateWorld.layout(Work.between("builders", low, high)), at: 61)
        #expect(reading[0].hasSuffix("None of \(low) to \(high) agents has ended, and none runs."))
        #expect(reading.contains { $0.hasSuffix(". builders, \(low) to \(high) Opus agents at high: \(said), as estimated.") })
    }

    /// Seven builders, of which one was stopped at 6, told to go on at 8, and ended at 10. At 12 it is one of the seven, and nothing is to come. At 71 the work has
    /// ended. Stopped again it has not gone on, and the seventh is still to come.
    @Test func `an agent that was stopped and told to go on has its place again`() throws {
        var world = EstimateWorld.unlearned()
        for place in 0..<7 { world.launch("n\(place)", taking: 1, at: 1, outcome: place == 0 ? .aborted : .answer) }
        let layout = try EstimateWorld.layout(EstimateWorld.builders())
        #expect(Self.said(world, layout, at: 12)[0].hasSuffix("6 of 7 agents have ended, and none runs."))
        world.ask("n0", taking: 1, at: 8)
        let reading = Self.said(world, layout, at: 12)
        #expect(reading[0].hasSuffix("7 of 7 agents have ended, and none runs."))
        #expect(!reading.contains { $0.contains("to come") })
        #expect(Self.said(world, layout, at: 71)[0].hasPrefix("QotaFolio's account"))
        world.runs[world.runs.endIndex - 1].outcome = .aborted
        #expect(Self.said(world, layout, at: 71).contains { $0.hasSuffix("part 1 is still to come.") })
    }

    // MARK: - When it has ended

    /// Seven that took a unit each, and one that no line has at 0.05, while the session went from 10 requests to 28 at 0.07 each.
    static func ended() -> EstimateWorld {
        var world = EstimateWorld.unlearned()
        for place in 0..<7 { world.launch("n\(place)", taking: 1, at: 1, minutes: 60, session: (10, 28)) }
        world.launch("look", taking: 0.05, at: 3, "claude-haiku-5-5", "low", type: "Explore", session: (12, 14))
        world.runs.append(EstimateWorld.run("loop", "c", .main, .person, parent: nil, "claude-opus-5-6", "high", type: nil, at: -1, minutes: 64, requests: 20,
                                            context: (200_000, 220_000), tokens: EstimateWorld.units(1.4), outcome: .answer, session: nil))
        return world
    }

    /// From 10 to 28 are 18 requests, and one more reads the last report: 19. With the one that launched them 20 at 0.07 are 1.4 units, 0.28 percent. All of it is 7 + 1.4 +
    /// 0.05 = 8.45, 1.69, where 6.8948 were said: 1.379, from 0.437 to 4.77.
    @Test func `the worked account, whole`() throws {
        let layout = try EstimateWorld.layout(EstimateWorld.builders()), kept = EstimateWorld.unlearned().kept(layout)
        #expect(Self.text(Self.ended(), kept, layout, at: 78, over: 78) == """
        QotaFolio's account of the estimate of Mon 28 Dec 14:02 (Europe/London), at 15:20: seven stories.

        On Personal's week it took 1.7%. The estimate was about 1.4% (0.4 to 5%), so it ended inside its range.

                                             estimated    took
          builders, 7 Opus agents at high    1.1%         1.4%
          This session's own turns           0.3%         0.3%          19 requests, where about 16 were estimated
          In no part                         none         under 0.1%    1 Haiku agent at low, of type Explore
        """)
        #expect(Self.text(Self.ended(), kept, nil, at: 78, over: 78) == """
        QotaFolio's account of the estimate of Mon 28 Dec 14:02 (Europe/London), at 15:20.

        On Personal's week it took 1.7%. The estimate was about 1.4% (0.4 to 5%), so it ended inside its range.

                                              estimated    took
          Part 1, 7 Opus agents at high       1.1%         1.4%
          Part 2, this session's own turns    0.3%         0.3%          19 requests, where about 16 were estimated
          In no part                          none         under 0.1%    1 Haiku agent at low, of type Explore
        """)
    }

    /// The last end is at 61. Until an hour later it is a reading, unless the session said that the work was over.
    @Test func `the work has ended after a quiet hour, or when the session says so`() throws {
        let layout = try EstimateWorld.layout(EstimateWorld.builders())
        func isAccount(at minutes: Double, over: Double? = nil) -> Bool { Self.said(Self.ended(), layout, at: minutes, over: over)[0].hasPrefix("QotaFolio's account") }
        #expect(!isAccount(at: 120) && isAccount(at: 122) && isAccount(at: 70, over: 70))
        // With an eighth builder laid out it does not end by itself.
        let eight = try EstimateWorld.layout(EstimateWorld.builders(8))
        #expect(!Self.said(Self.ended(), eight, at: 600)[0].hasPrefix("QotaFolio's account"))
    }

    /// Eight builders are 6.4288 units. Two scouts that never ran stay in the estimate, 2 × 0.8036 / 3.24 = 0.496: with ten agents the session's part is 0.04 + 0.2 + 1.056 + 0.048 = 1.344, and
    /// 8.2688 are 1.654 percent, from 0.524 to 5.72.
    @Test func `parts that did not run, and one that ran short`() throws {
        var world = Self.ended()
        for place in 0..<7 { world.launch("n\(place)-2", taking: 1, at: 2, "claude-opus-5-6", "max", session: (12, 14)) }
        let scouts = EstimateWorld.line("scouts", #""model": "opus", "effort": "low", "count": {"counted": 2}"#)
        let layout = try EstimateWorld.layout(EstimateWorld.builders(8), scouts), said = Self.said(world, layout, at: 78, over: 78)
        #expect(said[2] == "On Personal's week it took 3%. The estimate was about 1.7% (0.5 to 6%), so it ended inside its range.")
        #expect(said.contains { $0.hasPrefix("builders, 8 Opus agents at high ") && $0.hasSuffix(" 7 of 8 ran") })
        #expect(said.contains { $0.hasPrefix("scouts, 2 Opus agents at low ") && $0.hasSuffix(" none of 2 ran") })
    }

    /// Forty scouts that never ran are 32.144 units beside the builders' 5.6252, and for 47 agents the session's part is 0.04 + 0.94 + 1.056 + 0.2256 = 2.2616: 40.0308, 8.006 percent, from
    /// 2.54 to 27.7. The 8.45 that it took are 1.69 percent. They are 0.21 of what was said, and the low end is 0.317.
    @Test func `the account and the next estimate judge one work alike`() throws {
        let scouts = EstimateWorld.line("scouts", #""model": "opus", "effort": "high", "count": {"counted": 40}"#), layout = try EstimateWorld.layout(EstimateWorld.builders(), scouts)
        #expect(Self.said(Self.ended(), layout, at: 78, over: 78)[2] == "On Personal's week it took 1.7%. The estimate was about 8% (2.5 to 28%), so it ended below its range.")
        let ended = try #require(Self.ended().account(EstimateWorld.unlearned().kept(layout), at: 78).ended)
        #expect(isNear(ended.said, 40.0308) && isNear(ended.took, 8.45) && ended.took / ended.said < ended.ends.lowerBound)
    }

    @Test func `an estimate that nobody was launched for is not judged`() throws {
        let said = try Self.said(.unlearned(), EstimateWorld.layout(EstimateWorld.builders()), at: 78, over: 78)
        #expect(said[2] == "No agent was launched for this estimate, so nothing of it can be held against what was taken.")
        #expect(said.contains { $0.hasPrefix("builders, 7 Opus agents at high ") && $0.hasSuffix(" none of 7 ran") })
    }

    /// The list has no price of Opus 9.1, on which one turn of the session's ran, so what its turns took is not known. Without them 7.05 units are 1.41 percent, where 5.6252 were
    /// said: 1.125, from 0.357 to 3.89.
    @Test func `with a turn on a model that has no price the session's own turns are not known`() throws {
        var world = Self.ended()
        world.runs.append(EstimateWorld.run("loop too", "c", .main, .person, parent: nil, "claude-opus-9-1", "high", type: nil, at: 10, minutes: 5, requests: 2,
                                            context: (200_000, 220_000), tokens: EstimateWorld.units(1), outcome: .answer, session: nil))
        let layout = try EstimateWorld.layout(EstimateWorld.builders())
        #expect(Self.said(world, layout, at: 78, over: 78)[2] == "On Personal's week it took 1.4% without this session's own turns, which are not known. Without them the estimate was about 1.1% (0.4 to 4%), so it ended inside its range.")
        let ended = try #require(world.account(EstimateWorld.unlearned().kept(layout), at: 78).ended)
        #expect(isNear(ended.said, 5.6252) && isNear(ended.took, 7.05))
    }

    /// What the loop launched past the plan is judged with the parts: 8.45 units and 21 more, 29.45, are 5.89 percent, over 4.77. What an agent launched is not.
    @Test func `what the loop launched past the plan is judged, and what agents launched stands beside`() throws {
        let layout = try EstimateWorld.layout(EstimateWorld.builders())
        var world = Self.ended()
        for place in 0..<7 { world.launch("more\(place)", taking: 3, at: 2, session: (12, 14)) }
        let above = Self.said(world, layout, at: 78, over: 78)
        #expect(above[2] == "On Personal's week it took 6%. The estimate was about 1.4% (0.4 to 5%), so it ended above its range.")
        #expect(above.contains { $0.hasPrefix("In no part ") && $0.hasSuffix("7 Opus agents at high and 1 Haiku agent at low, of type Explore") })
        world = Self.ended()
        for place in 0..<7 { world.launch("more\(place)", taking: 1, at: 2, by: "n0") }
        let beside = Self.said(world, layout, at: 78, over: 78)
        #expect(beside[2] == "On Personal's week it took 1.7%. The estimate was about 1.4% (0.4 to 5%), so it ended inside its range.")
        #expect(beside[3] == "Beside it, agents that these agents launched took 1.4%, which the estimate did not count.")
    }

    /// The checker's part of the estimate is 0.9711 units, 0.194 percent. It took 0.1 units and the session 1.4: 0.3.
    @Test func `the session's own work is on neither side`() throws {
        var world = EstimateWorld.unlearned()
        world.launch("one", taking: 0.1, at: 1, minutes: 60, session: (10, 28))
        world.runs.append(Self.ended().runs.last!)
        let said = try Self.said(world, EstimateWorld.layout(ComparisonTests.drawnHere, ComparisonTests.checker), at: 78, over: 78)
        #expect(said[2] == #"On Personal's week it took 0.3% without "drawn here", which this session did itself among its other turns."#
            + " Without it the estimate was about 0.2% (0.1 to 0.7%), so it ended inside its range.")
        #expect(said.contains { $0.hasPrefix("drawn here, this session ") && $0.hasSuffix(" not told apart") })
    }

    /// A pane does not say the loop's count, so the session's part is on neither side. The pane's last turn ends at 61, it is
    /// over at 121, and an hour later, at 181, the work has ended.
    @Test func `with a pane the session's own turns are not known`() throws {
        var before = EstimateWorld.unlearned()
        before.agents(5, taking: 12, kind: .pane)
        var world = before
        world.launch("lead", taking: 12, at: 1, minutes: 60, kind: .pane)
        let layout = try EstimateWorld.layout(Work.line("lead", 1, #", "kind": "pane""#)), said = Self.said(world, layout, from: before, at: 182)
        #expect(!Self.said(world, layout, from: before, at: 180)[0].hasPrefix("QotaFolio's account"))
        #expect(said[2] == "On Personal's week it took 2.4% without this session's own turns, which are not known. Without them the estimate was about 2.4% (0.8 to 8%), so it ended inside its range.")
    }

    /// An agent at 122 comes 61 minutes after the last end, and no part is short of it.
    @Test func `other work after a pause is named, and is in no figure`() throws {
        var world = Self.ended()
        world.launch("other", taking: 9, at: 122)
        world.launch("other too", taking: 9, at: 123)
        let said = try Self.said(world, EstimateWorld.layout(EstimateWorld.builders()), at: 130)
        #expect(said[2].hasPrefix("On Personal's week it took 1.7%."))
        #expect(said.last == "2 Opus agents at high began from 16:04 on, after an hour in which nothing of it ran, and no part was short of them. They are taken as other work.")
    }

    @Test func `neither text says a dollar`() throws {
        let layout = try EstimateWorld.layout(EstimateWorld.builders())
        for said in [Self.said(Self.begun(), layout, at: 29), Self.said(Self.ended(), layout, at: 78, over: 78)] {
            #expect(!said.contains { $0.contains("$") || $0.lowercased().contains("dollar") })
        }
    }
}
