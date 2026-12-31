import Foundation
import Kit
import Testing

/// Two layouts of one work, on `EstimateWorld`'s record with nothing learned: a usual Opus agent at high is 0.8036 units, a request
/// of the session 0.066, and a point of the week 5. A size is counted at 0.8 of what it says. With n agents that report alone the
/// session's own turns are 0.04 to launch, 0.02 for each brief, four requests for each of up to four agents, and 0.004 for each
/// report, which half the requests read again at 0.0001: 0.3282 for one agent, 0.9058 for three, 1.1952 for four, 1.2448 for six
/// and 1.2696 for seven.
@Suite("Two layouts of one work")
struct ComparisonTests {
    static let usual = #""model": "opus", "effort": "high", "count": {"counted": "#

    static func agents(_ id: String, _ does: String, _ count: Int, _ more: String = "") -> String {
        #"{"id": "\#(id)", "does": "\#(does)", "agents": {\#(usual)\#(count)}\#(more)}}"#
    }

    static func text(_ first: [String], _ changed: [String], in world: EstimateWorld = .unlearned()) throws -> String {
        func layout(_ lines: [String]) throws -> Takeoff { try Takeoff(json: Data(#"{"name": "seven stories", "lines": [\#(lines.joined(separator: ", "))]}"#.utf8)) }
        return ComparisonText.text(try world.comparison(layout(first), layout(changed)), on: world.shown())
    }

    static func said(_ first: [String], _ changed: [String], in world: EstimateWorld = .unlearned()) throws -> [String] {
        try text(first, changed, in: world).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static let drawnHere = #"{"id": "drawn here", "does": "draws six stories", "session": {"size": {"assumed": 6, "why": "six stories, each like a builder's"}}}"#
    static let checker = agents("checker", "checks each story", 1, EstimateWorld.size(1))
    static let ownRequests = "This session is taken to make as many requests as your usual agents of its own model and effort, and no past work tests that."
    static let whether = "Whether both layouts do the same work, and how large each part is, is their own word. No past work tests that."

    /// Drawn here is 6 × 20 requests × 0.066 × 0.8 = 6.336 units, 1.267 percent. Six builders are 3.8573, 0.771, and the checker 0.6429, 0.129. The
    /// session's own turns are 0.3282 for one agent, 0.066 percent, and 1.2696 for seven, 0.254. The wholes are 7.3071 and 5.7698: 1.461 percent, from 0.463 to
    /// 5.06, and 1.154, from 0.366 to 3.99, and the one is 0.79 of the other. What differs is 6.336 against 3.8573 + 0.9414 =
    /// 4.7987, 1.32 times. At size 4.6 the first is 4.6 × 1.056 + 0.9711 = 5.8287, still the dearer by 0.0589, and at 4.5 it is 5.7231,
    /// cheaper by 0.0467. A request leaves 1,500 tokens in the context: 0.8 × 6 × 20 × 1,500 = 144,000.
    @Test func `the worked case, whole`() throws {
        let builders = Self.agents("builders", "draws one story", 6, EstimateWorld.size(1))
        #expect(try Self.text([Self.drawnHere, Self.checker], [builders, Self.checker]) == """
        QotaFolio's comparison at Mon 28 Dec 14:02 (Europe/London): seven stories, as first laid out and as changed. Each percent is a share of Personal's week.

                                             first               as changed
          drawn here, this session           1.3%                none
          builders, 6 Opus agents at high    none                0.8%
          checker, 1 Opus agent at high      0.1%                0.1%                the same
          This session's own turns           0.1%                0.3%
          The whole                          1.5% (0.5 to 5%)    1.2% (0.4 to 4%)

        Weekly, 95% is left until Fri 13:00, so either fits.

        Who does what:
          Only in the first: drawn here, this session, draws six stories.
          Only as changed: builders, 6 Opus agents at high, each draws one story.
          This session makes about 4 requests while agents run in the first, and about 16 as changed.

        As changed comes to about 0.8 of the first. Without what is the same in both, the two stand 1.3 times apart. At that distance the order can still come out the other way round.
        The order turns round once "drawn here" is 4.5 of your usual agent or less, where the layout says 6.
        \(Self.ownRequests) What that work leaves in this session's context, about 144 thousand tokens, is re-read by every later request here, and no figure has it.
        \(Self.whether)
        The range is from 0.3 to 3.5 times the likely figure, which is meant as its middle. Much of that width is what a layout leaves out or guesses: agents that no part has, a number not known, a part that never runs. That is a fixed start, because none of your estimates can be held against its work yet. The rest of the width is how far usual agents miss, taken as half to twice, because no past body of work of yours of three agents or more can be held against earlier work yet. For work that a session does itself, a range like this is not tested.
        How large an agent is, is the layout's own judgement. Such judgements ran high where they were tested, and the figure allows for that.
        """)
    }

    /// Size 10 leaves 240,000 tokens, and a context holds 200,000. The 60 requests of size 3 write 120,000 to the cache and leave 90,000, and files of 180,000 tokens are 60,000
    /// past what they write: 0.8 × 150,000 = 120,000.
    @Test func `what the session's own work leaves in its context`() throws {
        func own(_ size: Double, _ reads: String = "") -> String {
            #"{"id": "drawn here", "does": "draws", "session": {"size": {"assumed": \#(size), "why": "so many"}\#(reads)}}"#
        }
        let builders = Self.agents("builders", "draws one story", 6, EstimateWorld.size(1))
        func left(_ tokens: String) -> String { "\(Self.ownRequests) What that work leaves in this session's context, \(tokens), is re-read by every later request here, and no figure has it." }
        #expect(try Self.said([own(10)], [builders]).contains(left("over 200 thousand tokens")))
        var world = EstimateWorld.unlearned()
        world.files["/w/docs.md"] = .file(bytes: 720_000)
        #expect(try Self.said([own(6)], [own(3, #", "reads": ["/w/docs.md"]"#), builders], in: world).contains(
            left("about 144 thousand tokens in the first and about 120 thousand tokens as changed")))
        // Two sizes of the session's own work, with no agents in its place, rest on the same requests.
        #expect(try !Self.text([own(6)], [own(3)]).contains(Self.ownRequests))
    }

    /// None ran at max, and ten at high made 20 requests each.
    @Test func `the requests of the session's own work that are those of another effort`() throws {
        var world = EstimateWorld.unlearned()
        world.session = CallingSession(model: "claude-opus-5-6", effort: .max, context: 200_000)
        let said = try Self.text([Self.drawnHere], [Self.agents("builders", "draws one story", 6, EstimateWorld.size(1))], in: world)
        #expect(said.contains("\nThis session is taken to make as many requests as your usual agents, and no past work tests that."
            + " You have run none at max, so its requests are those of your 10 at high: about 20 requests. What that work leaves in this session's context, "))
        #expect(!said.contains("of its own model and effort"))
    }

    /// Seven builders are 4.5002 units and three pairs of size 2 are 3.8573. The wholes are 5.7698 and 4.7631, 0.826. What differs is 4.5002 +
    /// 0.3638 against 3.8573: 1.261 times. At 0.8 the builders are 3.6001 and the first 4.8697, still the dearer, and at 0.7 it is 4.4198.
    @Test func `agents on both sides`() throws {
        let said = try Self.said([Self.agents("builders", "draws one story", 7, EstimateWorld.size(1))], [Self.agents("pairs", "draws two stories", 3, EstimateWorld.size(2))])
        #expect(said.contains("As changed comes to about 0.8 of the first. Without what is the same in both, the two stand 1.3 times apart."
            + " At that distance the order can still come out the other way round."))
        #expect(said.contains(#"The order turns round once "builders" is 0.7 of your usual agent or less, where the layout says 1."#))
    }

    /// Six builders are 3.8573 and three 1.9286, with a joiner of 0.3214 beside them. The wholes are 5.1021 and 1.9286 + 0.3214 + 1.1952 =
    /// 3.4453, 0.675. What differs is 1.9286 + 0.0496 = 1.9782 against 0.3214, 6.2 times, and 0.989 is over 0.643. With each of the three at
    /// 1.8 the changed one is 3.4716 + 1.5166 = 4.9882, still the cheaper, and at 1.9 it is 5.1811.
    @Test func `the same work in fewer agents, with something small beside them`() throws {
        let said = try Self.said([Self.agents("builders", "draws one story", 6, EstimateWorld.size(1))],
                                 [Self.agents("builders", "draws one story", 3, EstimateWorld.size(1)), Self.agents("joiner", "joins them", 1, EstimateWorld.size(0.5))])
        let order = try #require(said.firstIndex { $0.hasPrefix("As changed comes") })
        #expect(Array(said[order...(order + 3)]) == [
            "As changed comes to about 0.7 of the first. Without what is the same in both, the two stand 6.2 times apart.",
            #"The order turns round once each of the 3 "builders", as changed, is 1.9 of your usual agent or more, where the layout says 1."#,
            #"There are fewer "builders" as changed, and that takes less if each does what it does in the first."#,
            Self.whether,
        ])
        #expect(said.contains { $0.hasPrefix("builders, 6 Opus agents at high") && $0.hasSuffix("3 fewer") })
    }

    /// No size and nothing new: 6 × 0.8036 + 1.2448 = 6.0664 against 3 × 0.8036 + 0.9058 = 3.3166, 0.547.
    @Test func `one side with nothing of its own`() throws {
        let six = [Self.agents("builders", "draws one story", 6)], three = [Self.agents("builders", "draws one story", 3)]
        let noSizes = "Neither layout says how large an agent's work is, so each is taken as a usual one, and fewer agents read as less work."
        let said = try Self.said(six, three), order = try #require(said.firstIndex { $0.hasPrefix("As changed comes") })
        #expect(Array(said[order...(order + 3)]) == [
            "As changed comes to about 0.5 of the first. As changed has nothing that the first does not have, and less of it.",
            #"There are fewer "builders" as changed, and that takes less if each does what it does in the first."#, noSizes, Self.whether,
        ])
        let turned = try Self.said(three, six)
        #expect(turned.contains("As changed comes to about 1.8 times the first. The first has nothing that the work as changed does not have, and less of it."))
        #expect(turned.contains(#"There are fewer "builders" in the first, and that takes less if each does what it does as changed."#))
        #expect(turned.contains { $0.hasPrefix("builders, 3 Opus agents at high") && $0.hasSuffix("3 more") })
    }

    /// The same six briefs for six agents and for three. Each of the three is two usual agents, so the three are no fewer of the same.
    @Test func `briefs shared among fewer agents make other agents of them`() throws {
        let briefs = #", "briefs": [\#(Array(repeating: #"{"text": "Draw."}"#, count: 6).joined(separator: ", "))]"#
        let said = try Self.said([Self.agents("builders", "draws", 6, briefs)], [Self.agents("builders", "draws", 3, briefs)])
        #expect(said.contains("builders: 6 Opus agents at high in the first, 3 Opus agents at high as changed."))
        #expect(!said.contains { $0.hasPrefix("There are fewer") || $0.hasPrefix("Neither layout says") })
    }

    @Test func `two that do not differ, but for what a part does`() throws {
        let one = try Self.said([Self.checker], [Self.checker])
        #expect(one.contains("Nothing in the two layouts differs in what it takes."))
        #expect(!one.contains("Who does what:") && !one.contains { $0.hasPrefix("The order turns") })
        let other = try Self.said([Self.checker], [Self.agents("checker", "checks the first story", 1, EstimateWorld.size(1))])
        #expect(other.contains("Nothing in the two layouts differs in what it takes."))
        #expect(other.contains("checker: checks each story in the first, and checks the first story as changed."))
    }

    /// Seven of size 1.4 are 6.3002 units against 4.5002, with the same turns of the session's. They are the cheaper at 0.9, not at 1.
    @Test func `a part whose size changed`() throws {
        let said = try Self.said([Self.agents("builders", "draws", 7, EstimateWorld.size(1))], [Self.agents("builders", "draws", 7, EstimateWorld.size(1.4))])
        #expect(said.contains(#"The order turns round once "builders", as changed, is 0.9 of your usual agent or less, where the layout says 1.4."#))
        #expect(said.contains("builders: 7 Opus agents at high of size 1 in the first, 7 Opus agents at high of size 1.4 as changed."))
    }

    /// Seven builders are as they were, and the first says their size: 4.5002 units on either side. The checker has the size it had, on a model whose usual agent is another.
    @Test func `a line that says no size has that of the first, and an old size against another usual agent is said`() throws {
        var world = EstimateWorld.unlearned()
        world.usualSonnet()
        let sonnet = #"{"id": "checker", "does": "checks each story", "agents": {"model": "sonnet", "effort": "high", "count": {"counted": 1}\#(EstimateWorld.size(1))}}"#
        let said = try Self.said([Self.agents("builders", "draws", 7, EstimateWorld.size(1)), Self.checker], [Self.agents("builders", "draws", 7), sonnet], in: world)
        #expect(said.contains { $0.hasPrefix("builders, 7 Opus agents at high") && $0.hasSuffix(" the same") })
        #expect(said.contains(#""checker" says the size it had, 1, against another usual agent than in the first."#))
        // The session's own model by its name is the same usual agent.
        let named = Self.checker.replacingOccurrences(of: #""model": "opus""#, with: #""model": "session""#)
        #expect(try Self.text([Self.checker], [named], in: world).contains("Nothing in the two layouts differs in what it takes."))
    }

    /// A message is sized against past messages, and seven of size 6 without a word on it as changed are the same seven.
    @Test func `messages that say no size have that of the first`() throws {
        var world = EstimateWorld.unlearned()
        for _ in 0..<5 {
            world.agents(1)
            world.turn(.message, taking: 1)
        }
        let builders = { (size: String) in Self.agents("builders", "draws", 7, size) }, back = { (size: String) in Self.agents("sent back", "corrects", 7, #", "again": "builders""# + size) }
        let said = try Self.said([builders(EstimateWorld.size(1)), back(EstimateWorld.size(6))], [builders(""), back("")], in: world)
        #expect(said.contains("Nothing in the two layouts differs in what it takes."))
    }

    // MARK: - When nothing is on one side, or nothing is apart

    /// The first has no figure, or none of its builders, so it takes nothing: 3 × 0.8036 + 0.9058 = 3.3166 units are no multiple of that.
    @Test(arguments: [#"{"id": "drawn here", "does": "draws a story", "session": {}}"#, agents("builders", "draws one story", 0)])
    func `a first that takes nothing`(line: String) throws {
        let three = Self.agents("builders", "draws one story", 3)
        let said = try Self.said([line], line.contains("session") ? [line, three] : [three])
        #expect(said.contains("The first has nothing that the work as changed does not have, and less of it."))
        #expect(!said.contains { $0.contains(" comes to ") })
    }

    /// One agent of size 6 is 4.8 usual agents and six of size 0.9 are 4.32. By the worked case the session's own turns add 0.3282 to the one and 1.2448
    /// to the six, 4.1855 units against 4.7164, so without them the order is not known.
    @Test func `with no session the order is not said`() throws {
        var world = EstimateWorld.unlearned()
        world.session = nil
        let said = try Self.said([Self.agents("one", "draws six stories", 1, EstimateWorld.size(6))], [Self.agents("six", "draws one story", 6, EstimateWorld.size(0.9))], in: world)
        #expect(said.contains("Which takes less is not said, because this session's own turns have no figure: the model, effort or context of the session that asks is not known."))
        #expect(said.contains { $0.hasPrefix("This session's own turns ") && $0.hasSuffix(" not known") })
        #expect(!said.contains { $0.hasPrefix("As changed comes") || $0.hasPrefix("The order turns") })
    }

    /// An eighth of what agents take is asked of them later. The same three lines in another order are the same work, though a sum of theirs ends in another last digit.
    /// Under other ids they are other work that takes as much.
    @Test func `the order of the lines is no difference`() throws {
        var world = EstimateWorld()
        for asked in 0..<10 {
            world.agents(1)
            if asked < 5 { world.turn(.message, taking: 0.2009) }
        }
        world.turns(8)
        world.account("Personal")
        func lines(_ more: String = "") -> [String] { [0.4, 1.1, 2.3].map { Self.agents("size \($0)\(more)", "draws", 1, EstimateWorld.size($0)) } }
        let same = try Self.said(lines(), lines().reversed(), in: world)
        #expect(same.contains("Nothing in the two layouts differs in what it takes."))
        #expect(same.contains { $0.hasPrefix("What agents are asked later ") && $0.hasSuffix(" the same") })
        let renamed = try Self.said(lines(), lines(" again").reversed(), in: world)
        #expect(renamed.contains { $0.hasPrefix("As changed comes to about as much as the first. Without what is the same in both, the two come to about the same.") })
        #expect(!renamed.contains { $0.hasPrefix("The order turns") })
    }

    // MARK: - A number that is not known yet

    static func between(_ id: String, _ low: Int, _ high: Int) -> String {
        #"{"id": "\#(id)", "does": "fixes", "agents": {"model": "opus", "effort": "high", "count": {"between": [\#(low), \#(high)], "why": "not known"}}}"#
    }

    /// Five more agents at the middle are 4.018 units, and the session's turns for 25 are 0.1 over those for 21: 4.12 against the reviewer's 0.8036, 5.1 times.
    /// The reviewer runs up to 1.6. With none or one more agent, which 2 draws in 11 have, the first has 0.8 units or less alone, so a tenth of the
    /// draws are under that. The twenty in both say nothing of it, whether the open number has a line of its own or is theirs.
    @Test(arguments: [[agents("builders", "builds", 20), between("fixers", 0, 10)], [between("builders", 20, 30)]])
    func `what is the same in both does not narrow the range of what differs`(first: [String]) throws {
        let said = try Self.said(first, [Self.agents("builders", "builds", 20), Self.agents("reviewer", "reviews", 1)])
        #expect(said.contains { $0.hasSuffix("Without what is the same in both, the two stand 5.1 times apart. At that distance the order can still come out the other way round.") })
    }

    /// From 0 to 10 are 5 at the middle. Four are fewer than that and five as many, and yet none to three may come. Against 6 the 0 to 2
    /// are 1: five more with 1.2448 − 0.3282 of the session's are 4.93 units, 2.47 at a half, and one more than 1 is 1.09 with the session's, 2.18 at twice.
    @Test func `an open number against a known one of the same agents`() throws {
        let open = [Self.between("fixers", 0, 10)]
        func known(_ count: Int) -> [String] { [Self.agents("fixers", "fixes", count)] }
        #expect(try Self.said(open, known(4)).contains { $0.hasSuffix(" As changed has nothing that the first does not have, and is likely to have less of it."
            + " A number is not known yet, so the order can come out the other way round.") })
        #expect(try Self.said(open, known(5)).contains("The two layouts are likely to take the same. A number is not known yet, so either can come out the dearer."))
        #expect(try Self.said([Self.between("fixers", 0, 2)], known(6)).contains { $0.hasSuffix(" The first has nothing that the work as changed does not have, and less of it.") })
        #expect(try Self.said(open, open).contains("Nothing in the two layouts differs in what it takes."))
    }

    // MARK: - Another model

    /// Sonnet's list price is half of Opus's for every kind of token, and a unit of it takes 1.4 times what one of Opus takes: 0.7.
    @Test func `a part whose model changed says what the same tokens come to there`() throws {
        var world = EstimateWorld.unlearned()
        world.usualSonnet()
        let sonnet = #"{"id": "checker", "does": "checks each story", "agents": {"model": "sonnet", "effort": "high", "count": {"counted": 1}}}"#
        let said = try Self.said([Self.agents("checker", "checks each story", 1)], [sonnet], in: world)
        #expect(said.contains("checker: 1 Opus agent at high in the first, 1 Sonnet agent at high as changed. The same tokens on Sonnet would come to about 0.7 of what they do on Opus."))
        #expect(said.contains("Your usual agent of each was given other work, so these figures do not say what the same work takes on another model or effort."))
        // The caution hangs on no id.
        let renamed = sonnet.replacingOccurrences(of: #""id": "checker""#, with: #""id": "reader""#)
        let others = try Self.said([Self.agents("checker", "checks each story", 1)], [renamed], in: world)
        #expect(others.contains { $0.hasPrefix("Your usual agent of each was given other work") } && !others.contains { $0.contains("The same tokens") })
    }

    /// An agent wrote 50,000 tokens, a unit of Opus and 0.025 of Haiku. Its five requests held 80, 100, 120, 140 and 160 thousand tokens, and 420
    /// of the 600 are above a hundred thousand: 1 + 4 × 0.7 = 3.8 times, 0.095. Without that it would read as under 0.1. The older table
    /// says no tokens, and then nothing is said.
    @Test func `the same tokens on Haiku count its dearer requests, and are left out when no agent says them`() throws {
        var world = EstimateWorld()
        world.agents(10, requests: 5, context: (80_000, 160_000), tokens: EstimateWorld.units(1))
        world.turns(8)
        world.account("Personal")
        let haiku = #"{"id": "checker", "does": "checks each story", "agents": {"model": "haiku", "effort": "high", "count": {"counted": 1}}}"#
        let first = [Self.agents("checker", "checks each story", 1)], same = "The same tokens on Haiku would come to about 0.1 of what they do on Opus."
        #expect(try Self.text(first, [haiku], in: world).contains(same))
        world.runs.removeAll { $0.kind == .subagent }
        for place in 0..<10 { world.rows.append(LadderTests.row("b\(place)", 1)) }
        #expect(try !Self.text(first, [haiku], in: world).contains("The same tokens"))
    }

    // MARK: - What is not set beside each other

    @Test func `sizes in one layout alone`() throws {
        let builders = Self.agents("builders", "draws one story", 6)
        // The checker says a size in both, and cancels. A message is sized against past messages.
        let back = #"{"id": "sent back", "does": "corrects", "agents": {\#(Self.usual)2}, "again": "builders"}}"#
        #expect(throws: Comparison.Unlike.self) { try Self.text([Self.drawnHere, Self.checker], [builders, Self.checker]) }
        do {
            _ = try Self.text([Self.drawnHere, Self.checker], [builders, Self.checker, back])
        } catch {
            #expect("\(error)" == "These two layouts are not set beside each other yet. Of the parts that differ, \"drawn here\" says a size and \"builders\" says none, and work with a size is"
                + " counted by another measure than work without. A size is what one agent of the part takes against your usual agent of its model and effort: 1 is usual."
                + " With one on \"builders\" too, the two can be compared.")
        }
        let sized = Self.agents("builders", "draws one story", 6, EstimateWorld.size(1))
        #expect(throws: Never.self) { try Self.text([Self.drawnHere, Self.checker], [sized, Self.checker, back]) }
    }

    /// Six builders and the session's turns are 6.0664 units, 1.213 percent.
    @Test func `a part with no figure`() throws {
        let itself = #"{"id": "drawn here", "does": "draws a story", "session": {}}"#
        let said = try Self.said([itself, Self.agents("builders", "draws one story", 3)], [Self.agents("builders", "draws one story", 6)])
        #expect(said.contains { $0.hasPrefix("drawn here, this session ") && $0.contains(" not known ") && $0.hasSuffix(" none") })
        #expect(said.contains { $0.hasPrefix("The whole ") && $0.contains(#"0.7% (0.2 to 2.3%) without "drawn here""#) && $0.hasSuffix("1.2% (0.4 to 4%)") })
        #expect(said.contains(#"Which takes less is not said, because "drawn here" has no figure: the layout does not say how large this session's own work is."#))
        #expect(said.contains("Weekly, 95% is left until Fri 13:00, so what is counted of either fits."))
        #expect(!said.contains { $0.hasPrefix("As changed comes") })
    }

    // MARK: - Another account

    /// Four agents: 3.2144 units of Opus, or 4 of Fable, and 1.1952 of the session's. On Personal, with no limit of Fable's own, both cost 5
    /// a point: 0.882 against 1.039 percent. On Side a point of Opus costs 5 and one of Fable 20: 0.882 against 0.2 + 0.239 = 0.439.
    @Test func `two accounts on which the order is not the same`() throws {
        var world = EstimateWorld.unlearned()
        for place in 0..<10 {
            world.rows.append(AgentRun(agent: "f\(place)", model: "claude-fable-5-2", effort: "high", startedAt: EstimateWorld.time(-40_005), endedAt: EstimateWorld.time(-40_000), dollars: 1))
        }
        let resets = EstimateWorld.friday.addingTimeInterval(3600)
        let side = Account(id: AccountID("Side"), provider: .anthropic, name: "Side", order: 1, status: .connected, identity: nil)
        world.accounts.append(side)
        // Two points of the week at each rise, one of them Fable's, which is two of Fable's own limit.
        let polls = [(-400.0, 1.0, 4.0), (-350, 3, 6), (-300, 5, 8), (-250, 7, 10), (-200, 7, 10), (-150, 7, 10), (-100, 7, 10), (-50, 7, 10), (-1, 7, 10)]
        world.readings.append(polls.map { at, week, fable in
            SentReading(account: side.id, at: EstimateWorld.time(at), limits: [.init(kind: .week, used: week, resets: resets), .init(kind: .modelWeek("Fable"), used: fable, resets: resets)])
        })
        for minute in [-320.0, -270] {
            world.spend.append(SpentMinute(at: EstimateWorld.time(minute), week: ResetTime(resets), model: "claude-fable-5-2", dollars: 20))
            world.spend.append(SpentMinute(at: EstimateWorld.time(minute), week: ResetTime(resets), model: "claude-opus-5-6", dollars: 5))
        }
        let fable = #"{"id": "drafters", "does": "drafts", "agents": {"model": "fable", "effort": "high", "count": {"counted": 4}}}"#
        let said = try Self.said([Self.agents("builders", "draws", 4)], [fable], in: world)
        #expect(said.contains { $0.hasPrefix("As changed comes to about 1.2 times the first.") })
        #expect(said.contains("On Side's week: about 0.9% in the first, and about 0.4% as changed."))
    }
}
