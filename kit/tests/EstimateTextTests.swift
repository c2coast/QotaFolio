import Foundation
import Kit
import Testing

/// What an estimate says, on `EstimateWorld`'s record: a point of Personal's week is 5 units of Opus, and a usual Opus agent at
/// high is 0.8036.
@Suite("An estimate, in words")
struct EstimateTextTests {
    static let closing = """
        A usual agent is the mean of your latest at that model and effort, whatever work they were given.
        The range is from 0.3 to 3.5 times the likely figure, which is meant as its middle. Much of that width is what a layout leaves out or guesses: agents that no part has, a number not known, a part that never runs. That is a fixed start, because none of your estimates can be held against its work yet. The rest of the width is how far usual agents miss, taken as half to twice, because no past body of work of yours of three agents or more can be held against earlier work yet.
        Percents are at the rate each account has lately counted such work.
        """

    static let closingWithPast = """
        A usual agent is the mean of your latest at that model and effort, whatever work they were given.
        The range is from 0.4 to 3 times the likely figure, which is meant as its middle. Much of that width is what a layout leaves out or guesses: agents that no part has, a number not known, a part that never runs. Of your 11 estimates that ran, 9 ended inside their range, 1 above it and 1 below, and 6 under the likely figure. They say nothing of what a session does itself, so the range is no narrower than a fixed start. The rest of the width is how far your usual agents miss, which leans on 12 of your past bodies of work of three agents or more and, while they are few, on half to twice. A body of work is what one session launched until ten quiet minutes.
        Percents are at the rate each account has lately counted such work.
        """

    /// 5.6252 and 1.2696 units are 1.125 and 0.254 percent, 1.379 together, and 81.6 and 18.4 in a hundred of it. One agent is
    /// 0.1607 percent, and one request of the session 0.0132. The range is from 0.317 to 3.46 times: 0.437 to 4.77.
    ///
    /// Beside twelve past bodies that took what was said and eleven kept estimates, `RangeTests` has it from 0.368 to 3.016 times: 0.508 to 4.16. Of
    /// the eleven 0.2 is below its range and 4 above it, and with the five from 0.5 to 0.9 six are under what was said.
    @Test(arguments: [false, true])
    func `the worked case, whole`(hasPast: Bool) throws {
        var world = EstimateWorld.worked()
        if hasPast {
            world.usualSonnet()
            for lead in 0..<12 { world.body("l\(lead)", at: -20_000, taking: [1, 1, 1]) }
            world.estimates([0.2, 0.5, 0.6, 0.7, 0.8, 0.9, 1.1, 1.2, 1.3, 1.5, 4])
        }
        let said = try world.text(EstimateWorld.layout(EstimateWorld.builders(), more: #""leftOut": ["Changes asked for after the stories are seen."], "#))
        #expect(said == """
        QotaFolio's estimate at Mon 28 Dec 14:02 (Europe/London): seven stories, laid out in 2 parts. Each percent is a share of that limit.

        Personal (Claude), this session's account, read 1 min ago
          Weekly, takes about 1.4% (\(hasPast ? "0.5 to 4%" : "0.4 to 5%")). 95% is left until Fri 13:00, so it fits.

        Where it goes, on Personal's week:
          1. builders, 7 Opus agents at high, each builds one story from its ticket: 1.1%.
             Each is taken as your usual Opus agent at high, about 0.16%: the mean of the latest 10, with 20 requests in about 6 minutes on a brief of 4,000 characters.
          2. This session's own turns, from the launch to the last report: 0.3%.
             When agents report one at a time, your sessions make about 16 requests in that time for four agents or more. Each re-reads the context, which is 200 thousand tokens now, and takes about 0.013%.

        What moves the range most: how far builders run past the usual agent.
        Not counted: changes asked for after the stories are seen, and any use of the account outside this work.
        Of this estimate, 82% stands on your usual agents and 18% on how your sessions work.
        \(hasPast ? Self.closingWithPast : Self.closing)
        """)
    }

    /// No Haiku agent is on record. The two helpers' briefs are 0.04 and their reports 1,000 tokens more: with nine agents the
    /// session's part is 0.04 + 0.18 + 1.056 + 0.0432 = 1.3192 units, 0.26 percent. The rest is 1.39 percent, from 0.44 to 4.81.
    @Test func `a part with no figure is said in its place, and every total says that it is without it`() throws {
        let helpers = #"{"id": "helpers", "does": "writes fixtures", "agents": {"model": "haiku", "effort": "low", "count": {"counted": 2}}}"#
        let said = try EstimateWorld.worked().said(EstimateWorld.layout(helpers, EstimateWorld.builders()))
        #expect(said[3] == "Weekly, takes about 1.4% (0.4 to 5%) without part 3. 95% is left until Fri 13:00, so what is counted fits.")
        #expect(said.contains("3. helpers, 2 Haiku agents at low, each writes fixtures: not known. Fewer than five Haiku agents are on record."))
    }

    /// Side has work of Fable alone, so Opus has no price there. The session is on Fable, whose requests cost 0.04 of context, 2,000
    /// × 16 and 500 × 40 a million: 0.092, and with the briefs of seven agents at 40 a million and their reports at 16 the
    /// session's part is 0.04 + 0.28 + 1.472 + 0.0616 = 1.8536 units. On Side, at 5 a point, that is 0.37 percent. Personal has
    /// no price of Fable, and there the builders stand alone at 1.125.
    @Test func `an account that lacks a price for a part has the rest without it`() throws {
        var world = EstimateWorld.worked()
        world.session = CallingSession(model: "claude-fable-5-2", effort: .high, context: 200_000)
        // Side's week resets an hour after Personal's, which tells the two apart.
        let resets = EstimateWorld.friday.addingTimeInterval(3600)
        let side = Account(id: AccountID("Side"), provider: .anthropic, name: "Side", order: 1, status: .connected, identity: nil)
        world.accounts.append(side)
        // Fable's own limit rises two points from -350 to -300 and again to -250, which are two of the week.
        let polls = [(-400.0, 2.0, 4.0), (-350, 3, 6), (-300, 4, 8), (-250, 5, 10), (-200, 5, 10), (-150, 5, 10), (-100, 5, 10), (-50, 5, 10), (-1, 5, 10)]
        world.readings.append(polls.map { at, week, fable in
            SentReading(account: side.id, at: EstimateWorld.time(at), limits: [.init(kind: .week, used: week, resets: resets), .init(kind: .modelWeek("Fable"), used: fable, resets: resets)])
        })
        for minute in [-320.0, -270] {
            world.spend.append(SpentMinute(at: EstimateWorld.time(minute), week: ResetTime(resets), model: "claude-fable-5-2", dollars: 5))
        }
        // Personal has a limit of Fable's own too, and nothing of Fable ran there.
        world.readings[0] = world.readings[0].map { SentReading(account: $0.account, at: $0.at, limits: $0.limits + [.init(kind: .modelWeek("Fable"), used: 0, resets: EstimateWorld.friday)]) }
        let said = try world.said(EstimateWorld.layout(EstimateWorld.builders()))
        #expect(Array(said[2...11]) == [
            "Personal (Claude), this session's account, read 1 min ago",
            "Weekly, takes about 1.1% (0.4 to 4%) without part 2. 95% is left until Fri 13:00, so what is counted fits.",
            "Fable, 100% is left until Fri 13:00, and what the work takes of it is not known yet.",
            "What part 2 takes here is not known yet: too little Fable work is on record on this account, and the figure comes as Claude Code does more of it here.",
            "",
            "Side (Claude), read 1 min ago",
            "Weekly, takes about 0.4% (0.1 to 1.3%) without part 1. 95% is left until Fri 14:00, so what is counted fits.",
            "Fable, takes about 0.7% (0.2 to 2.6%) without part 1. 90% is left until Fri 14:00, so what is counted fits.",
            "What part 1 takes here is not known yet: too little Opus work is on record on this account, and the figure comes as Claude Code does more of it here.",
            "",
        ])
        #expect(said.contains("2. This session's own turns, from the launch to the last report: not known. Too little Fable work is on record on this account."))
        #expect(said.contains("All of this estimate stands on your usual agents."))
    }

    @Test func `with nothing on record it says what is missing and what is left`() throws {
        var world = EstimateWorld()
        world.account("Personal", model: nil)
        #expect(try world.text(EstimateWorld.layout(EstimateWorld.builders())) == """
        QotaFolio's estimate at Mon 28 Dec 14:02 (Europe/London): seven stories, laid out in 2 parts. Each percent is a share of that limit.

        Personal (Claude), this session's account, read 1 min ago
          Weekly, 95% is left until Fri 13:00.

        What this work takes is not known yet: fewer than five Opus agents are on record and fewer than five turns of your sessions are on record, and the record fills as Claude Code works.
        """)
    }

    /// Six agents of ten minutes are judged by those that ran five or more: six of 8 minutes at 2 units, and not the ten above. No
    /// other ran so long, so there is nothing for the six to lean on: 2 units, 0.4 percent, and 2.4 for the six.
    /// The session's part is 0.04 + 0.12 + 1.056 + 0.0288 = 1.2448, 0.25 percent.
    @Test func `a head-count`() throws {
        var world = EstimateWorld.worked()
        world.agents(6, tokens: EstimateWorld.units(2), minutes: 8)
        #expect(try world.text(Takeoff(FanOut(words: ["6 opus high 14"]))) == """
        QotaFolio's estimate at Mon 28 Dec 14:02 (Europe/London): 6 Opus agents at high, 14 minutes each, laid out in 2 parts. Each percent is a share of that limit.

        Personal (Claude), this session's account, read 1 min ago
          Weekly, takes about 2.6% (0.8 to 9%). 95% is left until Fri 13:00, so it fits.

        Where it goes, on Personal's week:
          1. 6 Opus agents at high, 14 minutes each: 2.4%.
             Each is taken as your usual Opus agent at high, about 0.4%: the mean of the 6 on record that ran 7 minutes or more, with 20 requests in about 8 minutes on a brief of 4,000 characters.
          2. This session's own turns, from the launch to the last report: 0.2%.
             When agents report one at a time, your sessions make about 16 requests in that time for four agents or more. Each re-reads the context, which is 200 thousand tokens now, and takes about 0.013%.

        What moves the range most: how far the 6 Opus agents at high run past the usual agent.
        Not counted: any use of the account outside this work.
        Of this estimate, 91% stands on your usual agents and 9% on how your sessions work.
        A usual agent is the mean of your latest at that model and effort, whatever work they were given. Nothing of the work was read.
        The range is from 0.3 to 3.5 times the likely figure, which is meant as its middle. Much of that width is what a layout leaves out or guesses: agents that no part has, a number not known, a part that never runs. That is a fixed start, because none of your estimates can be held against its work yet. The rest of the width is how far usual agents miss, taken as half to twice, because no past body of work of yours of three agents or more can be held against earlier work yet.
        Percents are at the rate each account has lately counted such work.
        """)
    }

    // MARK: - A part

    /// 1.4 of 0.8036, counted at 0.8, is 0.900032 units, 0.18 percent, and three are 2.700096. The session's part, for three agents that
    /// report alone, is 0.04 + 0.06 + 12 × 0.066 + 0.0138 = 0.9058: 25.1 in a hundred of the whole. What a usual agent takes is left
    /// out: beside 0.18 it would show what is allowed for a size.
    @Test func `a size the layout gives, with the usual agent it is of`() throws {
        let said = try EstimateWorld.worked().said(EstimateWorld.layout(EstimateWorld.builders(3, #", "size": {"assumed": 1.4, "why": "Each story has five scenes."}"#)))
        #expect(said.contains("The layout takes each as 1.4 of your usual Opus agent at high: each story has five scenes."
            + " That comes to about 0.18% each. That usual agent is the mean of the latest 10, with 20 requests in about 6 minutes on a brief of 4,000 characters."))
        #expect(said.contains("Of this estimate, 75% stands on what the layout assumes or does not know yet and 25% on how your sessions work."))
        #expect(said.contains("How large an agent is, is the layout's own judgement. Such judgements ran high where they were tested, and the figure allows for that."))
    }

    /// 10,000 tokens to carry are 0.05 written and 19 × 0.002 read again: 0.088 units, 0.018 percent. With them one agent is 0.8916, 0.18.
    @Test func `the price of one has all in it, and says what of it is not the usual agent's`() throws {
        var world = EstimateWorld.worked()
        world.files["/w/shared.md"] = .file(bytes: 40_000)
        #expect(try world.said(EstimateWorld.layout(EstimateWorld.builders(7, #", "carries": ["/w/shared.md"]"#))).contains(
            "Each comes to about 0.18%, counting about 0.018% for what each carries from its start."
                + " Your usual Opus agent at high takes about 0.16%: the mean of the latest 10, with 20 requests in about 6 minutes on a brief of 4,000 characters."))
    }

    @Test func `more briefs than agents, and a type with its count`() throws {
        var world = EstimateWorld.worked()
        world.agents(2, type: "reviewer")
        let two = #", "type": "reviewer", "briefs": [{"text": "a"}, {"text": "b"}, {"text": "c"}, {"text": "d"}]"#
        #expect(try world.said(EstimateWorld.layout(EstimateWorld.builders(2, two))).contains(
            "Each has 2 briefs, so it is taken as 2 of your usual Opus agent at high. That comes to about 0.32% each. That usual agent takes about 0.16%:"
                + " the mean of the latest 12, leaning to the 2 of them of type reviewer, with 20 requests in about 6 minutes on a brief of 4,000 characters."))
    }

    /// Ten jobs at any count, each a usual agent: 8.036 units, and a workflow's session part is 0.106. That is 8.142, 1.628 percent
    /// of the week, from 0.516 to 5.63. The number of agents moves nothing.
    @Test func `more briefs than agents, whose number is not known yet`() throws {
        let briefs = Array(repeating: #"{"text": "Draw."}"#, count: 10).joined(separator: ", ")
        let said = try EstimateWorld.worked().said(EstimateWorld.layout(EstimateWorld.line("builders",
            #""model": "opus", "effort": "high", "kind": "workflow", "count": {"between": [2, 10], "why": "How they are shared out."}, "briefs": [\#(briefs)]"#)))
        #expect(said[3] == "Weekly, takes about 1.6% (0.5 to 6%). 95% is left until Fri 13:00, so it fits.")
        #expect(said.contains("Their number is not known yet: 2 to 10, how they are shared out. There are 10 briefs for 2 to 10 agents, and where the briefs"
            + " are more, each brief is taken as your usual Opus agent at high. That usual agent takes about 0.16%: the mean of the latest 10, with 20 requests"
            + " in about 6 minutes on a brief of 4,000 characters."))
        #expect(said.contains("What moves the range most: how far builders run past the usual agent."))
    }

    /// A film and a file that is not there have no tokens known, so nothing says how they stand to a usual agent's 57,000. A
    /// text of 400 bytes is a hundred tokens, and within.
    @Test(arguments: [(["/w/film.mov", "/w/gone.md"], false), (["/w/film.mov", "/w/note.md"], true)])
    func `what is read is within the usual only when some of it was measured`(reads: [String], isSaid: Bool) throws {
        var world = EstimateWorld.worked()
        world.files = ["/w/film.mov": .file(bytes: 9_000_000), "/w/gone.md": .missing, "/w/note.md": .file(bytes: 400)]
        let named = #""reads": ["\#(reads.joined(separator: #"", ""#))"]"#
        let itself = #"{"id": "stories", "does": "draws a story", "session": {"size": {"assumed": 1, "why": "one story"}, \#(named)}}"#
        let text = try world.text(EstimateWorld.layout(EstimateWorld.builders(7, ", " + named), itself))
        #expect(text.contains("What each reads is within what your usual agent reads.") == isSaid)
        #expect(text.contains("What it reads is within what so many requests bring in anyway.") == isSaid)
    }

    /// Low is two steps under high, which has ten: 0.8036 / 3.24 = 0.248 units, 0.05 percent.
    @Test func `an effort with few agents names the one it leans on`() throws {
        var world = EstimateWorld.worked()
        let layout = try EstimateWorld.layout(EstimateWorld.line("checkers", #""model": "opus", "effort": "low", "count": {"counted": 1}"#))
        #expect(world.said(layout).contains("It is taken as your usual Opus agent at low, about 0.05%."
            + " You have run none at low, so this leans on your 10 at high, moved by 2 usual steps between efforts."))
        world.agents(6, taking: 0.25, "low")
        #expect(world.said(layout).contains { $0.contains("You have run 6 at low, so this leans on your 10 at high,") })
    }

    /// Six messages at high and five at low, all of 1 unit. Fewer than ten at each, so high leans on all eleven.
    @Test func `work sent back stands on past messages`() throws {
        var world = EstimateWorld.worked()
        for place in 0..<11 {
            world.agents(1, taking: 1, place < 6 ? "high" : "low")
            world.turn(.message, taking: 1)
        }
        let back = EstimateWorld.line("sent back", #""model": "opus", "effort": "high", "count": {"stated": 2}, "again": "builders""#)
        let said = try world.said(EstimateWorld.layout(EstimateWorld.builders(), back))
        #expect(said.contains("2. sent back, 2 messages to builders, each checks one build: 0.4%."))
        #expect(said.contains("Each is taken as your usual later message to an Opus agent at high, about 0.2%."
            + " You have sent 6 at high, so this leans on your 11 such messages at every effort."))
    }

    /// From 0 to 20 checkers, 10 at the middle: 8.036 units, 1.6 percent. The highest is 3.46 times 3.2144 percent and the lowest 0. The
    /// session, whose requests and briefs the number moves too, swings less than half of that.
    @Test func `a number that is not known yet`() throws {
        let layout = try EstimateWorld.layout(EstimateWorld.line("checkers", #""model": "opus", "effort": "high", "count": {"between": [0, 20], "why": "How many findings there are."}"#))
        let said = EstimateWorld.worked().said(layout)
        #expect(said.contains("1. checkers, 0 to 20 Opus agents at high, each checks one build: 1.6%."))
        #expect(said.contains { $0.hasPrefix("Their number is not known yet: 0 to 20, how many findings there are. Each one takes about 0.16%.") })
        #expect(said.contains("What moves the range most: how many checkers there are."))
        #expect(said.contains { $0.hasPrefix("The range is from 0.3 to 3.5 times the likely figure, which is meant as its middle. The range is wider where a number is not known yet. Much of that width") })
    }

    /// The first case of the page's two ways, 6.336 units: 1.3 percent.
    @Test func `the session's own work, and the same with no word on its size`() throws {
        let itself = { (size: String) in #"{"id": "stories", "does": "draws six stories", "session": {\#(size)}}"# }
        let said = try EstimateWorld.worked().said(EstimateWorld.layout(itself(#""size": {"assumed": 6, "why": "six stories, each like a builder's"}"#)))
        #expect(said.contains("1. stories, this session, draws six stories: 1.3%."))
        #expect(said.contains("The layout takes it as 6 of your usual Opus agent at high: six stories, each like a builder's."
            + " Such an agent makes about 20 requests, and this session is taken to make as many for the same work, each re-reading its context, which is 200 thousand tokens now."))
        #expect(said.contains { $0.hasSuffix("For work that a session does itself, a range like this is not tested.") })
        #expect(try EstimateWorld.worked().said(EstimateWorld.layout(EstimateWorld.builders(), itself("")))
            .contains("3. stories, this session, draws six stories: not known: the layout does not say how large it is."))
    }

    /// Six times 20 requests at a price of one would be 1.6 percent beside the 1.3 that is said, and show the 0.8 that is allowed for a size.
    @Test func `beside the session's own work the price of a request is not said`() throws {
        let itself = #"{"id": "stories", "does": "draws six stories", "session": {"size": {"assumed": 6, "why": "six stories"}}}"#
        let said = try EstimateWorld.worked().said(EstimateWorld.layout(EstimateWorld.builders(), itself))
        #expect(said.contains { $0.hasPrefix("When agents report one at a time,") && $0.hasSuffix(" Each re-reads the context, which is 200 thousand tokens now.") })
    }

    /// Ten agents at high make 20 requests. One at max made 42: (42 + 10 × 20) / 11 = 22. Of the older table none says its requests.
    @Test func `the requests of a session's own work name the effort that they lean on`() throws {
        var world = EstimateWorld.worked()
        world.session = CallingSession(model: "claude-opus-5-6", effort: .max, context: 200_000)
        let layout = try EstimateWorld.layout(EstimateTests.itself(1)), taken = "This session is taken to make as many for the same work,"
        #expect(world.said(layout).contains { $0.contains(" You have run none at max, so its requests are those of your 10 at high: about 20 requests. \(taken)") })
        world.agents(1, "claude-opus-5-6", "max", requests: 42)
        #expect(world.said(layout).contains { $0.contains(" You have run 1 at max, so its requests lean on those of your 10 at high: about 22 requests. \(taken)") })
        world.rows.append(AgentRun(agent: "old", model: "claude-opus-5-6", effort: "max", startedAt: EstimateWorld.time(-500), endedAt: EstimateWorld.time(-490), dollars: 1))
        #expect(world.said(layout).contains { $0.contains(" Of your 2 at max, 1 has its requests on record, so its requests lean on those of your 10 at high: about 22 requests. \(taken)") })
    }

    @Test func `with no session known, only the agents have a figure`() throws {
        var world = EstimateWorld.worked()
        world.session = nil
        let layout = try EstimateWorld.layout(EstimateWorld.builders(), EstimateWorld.line("checkers", #""model": "session", "effort": "session", "count": {"counted": 3}"#))
        let said = world.said(layout)
        #expect(said.contains("Weekly, takes about 1.1% (0.4 to 4%) without parts 2 and 3. 95% is left until Fri 13:00, so what is counted fits."))
        #expect(said.contains("2. checkers, 3 agents on this session's model at this session's effort, each checks one build: not known. Which session asks is not known."))
        #expect(said.contains("3. This session's own turns, from the launch to the last report: not known. Which session asks is not known."))
    }

    /// The older table says what an agent took and how long, and nothing of its requests, so what carrying costs is not known.
    @Test func `on the first day, when only the older table has agents`() throws {
        var world = EstimateWorld()
        for place in 0..<10 { world.rows.append(LadderTests.row("b\(place)", 1)) }
        world.account("Personal")
        world.files["/w/shared.md"] = .file(bytes: 40_000)
        let said = try world.said(EstimateWorld.layout(EstimateWorld.builders(7, #", "carries": ["/w/shared.md"]"#)))
        #expect(said.contains("Each is taken as your usual Opus agent at high, about 0.2%: the mean of the latest 10, which ran about 10 minutes."
            + " What each is given beside its brief is not in the figure: how many requests such agents make is not on record."))
    }

    /// The older table says no requests. Forty agents of it at high took 1 unit in 10 minutes. The newer one has five at low, and
    /// then nine or ten at high, of 20 requests and 0.8036 units: (40 + 9 × 0.8036) / 49 = 0.964 and (40 + 8.036) / 50 = 0.961,
    /// both 0.19 percent. Ten can speak for the effort, and nine cannot.
    @Test(arguments: [(9, "49, which ran about 10 minutes."), (10, "50, with 20 requests in about 10 minutes on a brief of 4,000 characters.")])
    func `the requests of a usual agent are those of agents at its effort`(count: Int, ends: String) throws {
        var world = EstimateWorld()
        for place in 0..<40 { world.rows.append(LadderTests.row("b\(place)", 1)) }
        world.agents(5, "claude-opus-5-6", "low", requests: 2)
        world.agents(count)
        world.account("Personal")
        #expect(try world.said(EstimateWorld.layout(EstimateWorld.builders())).contains(
            "Each is taken as your usual Opus agent at high, about 0.19%: the mean of the latest \(ends)"))
    }

    /// Fifty Fable agents are on record, in the older table, so what is missing is their requests and not the agents.
    @Test func `the requests of every model's agents say that those of the session's own are missing`() throws {
        var world = EstimateWorld()
        world.agents(10)
        world.turns(5)
        for place in 0..<50 {
            world.rows.append(AgentRun(agent: "f\(place)", model: "claude-fable-5-2", effort: "high", startedAt: EstimateWorld.time(-500), endedAt: EstimateWorld.time(-490), dollars: 1))
        }
        world.account("Personal", model: "claude-fable-5-2")
        world.session = CallingSession(model: "claude-fable-5-2", effort: .high, context: 200_000)
        let itself = #"{"id": "stories", "does": "draws a story", "session": {"size": {"assumed": 1, "why": "one story"}}}"#
        #expect(try world.text(EstimateWorld.layout(itself)).contains(
            "Fewer than five Fable agents of yours have their requests on record, so its requests are those of agents of every model. Such an agent makes about 20 requests, and this session is taken"))
    }

    /// Four requests for each agent, so three agents are 12.
    @Test func `the session's habit is said for whole agents`() throws {
        let layout = try EstimateWorld.layout(EstimateWorld.line("checkers", #""model": "opus", "effort": "high", "count": {"between": [2, 3], "why": "How many findings there are."}"#))
        #expect(EstimateWorld.worked().said(layout).contains { $0.hasPrefix("When agents report one at a time, your sessions make about 12 requests in that time for three agents.") })
    }

    @Test func `too few launches on record, and the four requests that stand in`() throws {
        var world = EstimateWorld()
        world.agents(10, session: nil)
        world.turns(5)
        world.account("Personal")
        #expect(try world.said(EstimateWorld.layout(EstimateWorld.builders())).contains { $0.hasPrefix(
            "Taken as 16 requests in that time, an assumption: too few launches of yours are on record. Each re-reads the context,") })
    }

    // MARK: - What is not counted

    /// Ten files under the source and one is a brief: nine are named by no part, and eight of them are said.
    @Test func `files of the source that no part names`() throws {
        var world = EstimateWorld.worked()
        world.files["/w/"] = .folder(Dictionary(uniqueKeysWithValues: (0..<10).map { ("/w/\($0).md", 400) }))
        world.files["/w/0.md"] = .file(bytes: 400)
        let layout = try EstimateWorld.layout(EstimateWorld.builders(7, #", "briefs": [{"path": "/w/0.md"}]"#), more: #""source": ["/w/"], "#)
        #expect(world.said(layout).contains("Not counted: 9 files of the source that no part names"
            + " (/w/1.md, /w/2.md, /w/3.md, /w/4.md, /w/5.md, /w/6.md, /w/7.md, /w/8.md and 1 more), and any use of the account outside this work."))
    }

    /// A part that names a folder names what is under it, at any depth, and not a file whose name only starts like the folder's.
    @Test(arguments: ["/w/design", "/w/design/"])
    func `a folder that a part names holds its files`(folder: String) throws {
        var world = EstimateWorld.worked()
        world.files["/w"] = .folder(["/w/design/a.md": 400, "/w/design/deep/b.md": 400, "/w/design.md": 400])
        world.files[folder] = .folder(["/w/design/a.md": 400, "/w/design/deep/b.md": 400])
        let layout = try EstimateWorld.layout(EstimateWorld.builders(7, #", "reads": ["\#(folder)"]"#), more: #""source": ["/w"], "#)
        #expect(world.said(layout).contains("Not counted: 1 file of the source that no part names (/w/design.md), and any use of the account outside this work."))
    }

    /// A brief that is not there and a thousand fonts: the brief and seven fonts are named, and 1,001 less 8 are not.
    @Test func `files that nothing can measure are said up to eight`() throws {
        var world = EstimateWorld.worked()
        world.files["/w/fonts"] = .folder(Dictionary(uniqueKeysWithValues: (1000..<2000).map { ("/w/fonts/\($0).ttf", 400) }))
        let layout = try EstimateWorld.layout(EstimateWorld.builders(7, #", "briefs": [{"path": "/w/gone.md"}], "carries": ["/w/fonts"]"#))
        #expect(world.said(layout).contains("Not counted: /w/gone.md (not there), /w/fonts/1000.ttf (not text), /w/fonts/1001.ttf (not text), /w/fonts/1002.ttf (not text),"
            + " /w/fonts/1003.ttf (not text), /w/fonts/1004.ttf (not text), /w/fonts/1005.ttf (not text), /w/fonts/1006.ttf (not text),"
            + " 993 more that could not be measured, and any use of the account outside this work."))
    }

    /// Ten agents of sessions took 8.036 units, and one that one of them launched took 0.8036: a tenth.
    @Test func `agents of agents are said unless the layout has a line of them`() throws {
        var world = EstimateWorld.worked()
        world.agents(1, parent: "a0")
        let nested = "agents that these agents launch themselves, which came to 10% of your past agents' own work"
        #expect(try world.text(EstimateWorld.layout(EstimateWorld.builders())).contains(nested))
        let helpers = EstimateWorld.line("helpers", #""model": "opus", "effort": "high", "count": {"counted": 9}, "to": "builders""#)
        #expect(try !world.text(EstimateWorld.layout(EstimateWorld.builders(), helpers)).contains(nested))
    }

    /// 5 points are used. 330 builders take 55 percent with the session's part, and 110 at the higher figure. 1,200 take 199.
    @Test func `whether it fits is judged on the top of the range`() throws {
        let world = EstimateWorld.worked()
        #expect(try world.said(EstimateWorld.layout(EstimateWorld.builders(330)))[3].hasSuffix("so it likely fits."))
        #expect(try world.said(EstimateWorld.layout(EstimateWorld.builders(1200)))[3].hasSuffix("so it does not fit."))
    }

    /// Of 3 percent that are left a third is 1. Seven builders reach 4.77. One of size 10 is 6.4288 units and the session's part 0.3282, 1.35 percent and up to 4.68, and
    /// one agent has no others to be sized from it.
    @Test(arguments: [(97.0, EstimateWorld.builders(), true), (5, EstimateWorld.builders(), false), (97, EstimateWorld.builders(1, EstimateWorld.size(10)), false)])
    func `a range that passes a third of what is left of the week says when it narrows`(used: Double, line: String, isSaid: Bool) throws {
        var world = EstimateWorld()
        world.agents(10)
        world.turns(8)
        world.account("Personal", used: used)
        let narrows = "Asked for again as its agents end, this estimate sizes the rest from what they took, and the range narrows."
        #expect(try (world.said(EstimateWorld.layout(line)).last == narrows) == isSaid)
        #expect(try world.text(EstimateWorld.layout(line)).contains(narrows) == isSaid)
    }

    @Test func `no text says a dollar`() throws {
        let said = try EstimateWorld.worked().text(EstimateWorld.layout(EstimateWorld.builders(500)))
        #expect(!said.contains("$") && !said.lowercased().contains("dollar"))
    }
}
