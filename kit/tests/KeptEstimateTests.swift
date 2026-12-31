import Foundation
import Kit
import Testing

/// What is kept of an estimate and of what its work took: the two texts of JSON, what is in none of them, what settling takes out, and the account that is
/// printed from them alone. The world is `EstimateWorld`'s, and times are minutes from the estimate.
@Suite("An estimate as it is kept")
struct KeptEstimateTests {
    typealias Work = EstimateWorkTests

    /// The page's own example of what was said, with a line for what agents are sent back for, and of what it took, with every field.
    static let said = """
        {"v": 1, "level": 0.93, "low": 0.3, "high": 3.2,
         "asked": {"requests": 14, "units": {"opus": 0.82}},
         "lines": [
          {"who": "agents", "family": "opus", "effort": "high", "type": "general-purpose", "kind": "subagent", "lowest": 7, "highest": 7,
           "isKnown": true, "size": 1.0, "countedAs": 0.8, "usual": 1.0, "beside": 0, "one": {"opus": 0.8}, "likely": {"opus": 5.6}},
          {"who": "ownTurns", "likely": {"opus": 1.3}, "requests": 16},
          {"who": "agents", "family": "opus", "effort": "high", "kind": "subagent", "lowest": 0, "highest": 2, "isKnown": false, "again": 0},
          {"who": "ownWork", "size": 2}, {"who": "askedLater", "likely": {}}]}
        """
    static let took = """
        {"v": 1, "endedAt": 1798999200.0,
         "lines": [
          {"place": 0, "ran": 7, "took": {"opus": 7.0}, "each": [0.8, 0.9, 1.1, 1.0, 1.2, 0.9, 1.1], "stopped": 1, "unheard": 2, "inPart": 3},
          {"place": 1, "took": {"opus": 1.35}, "requests": 19}, {"place": 2, "ran": 1, "took": {"opus": 0.1}, "each": [0.1], "messages": 1}, {"place": 3}, {"place": 4, "took": {}}],
         "alike": [[0, 2], [1, 3]],
         "inNoPart": {"took": {"haiku": 0.05}, "messages": 2, "who": [{"family": "haiku", "effort": "low", "type": "Explore", "kind": "subagent", "agents": 1}]},
         "nested": {"took": {"opus": 0.5}, "who": [{"family": "opus", "kind": "workflow", "agents": 3}]}, "older": {"took": {"opus": 0.2}, "messages": 1},
         "other": {"from": 1799002800.0, "who": [{"family": "opus", "effort": "high", "kind": "subagent", "agents": 2}]},
         "running": 1,
         "session": {"requests": 21, "took": {"opus": 1.9}},
         "held": {"said": 6.9, "took": 8.4}}
        """

    static func row(_ said: String = said, _ took: String? = took, loop: String? = "c", overAt: Date? = nil) -> EstimateRow? {
        EstimateRow(number: 12, at: EstimateWorld.now, loop: loop, said: said, overAt: overAt, took: took)
    }

    private static func object(_ json: String) throws -> NSDictionary { try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary) }

    /// The example is read into values and written again as the same JSON, whatever the order of its fields.
    @Test func `both texts are read and written in the page's form`() throws {
        let row = try #require(Self.row())
        #expect(try Self.object(row.saidJSON) == Self.object(Self.said) && Self.object(try #require(row.tookJSON)) == Self.object(Self.took))
        let (said, took) = (row.said, try #require(row.took))
        #expect(said.level == 0.93 && said.ends == 0.3...3.2 && said.asked == KeptEstimate.Asked?.some(said.asked!) && said.asked?.requests == 14 && said.asked?.units == [.opus: 0.82])
        #expect(said.lines[0].agents?.type == "general-purpose" && said.lines[2].agents?.again == 0 && said.lines[3].who == .ownWork && said.lines[1].requests == 16)
        #expect(took.endedAt == Date(timeIntervalSince1970: 1_798_999_200) && took.lines[0].each.count == 7 && took.lines[1].requests == 19 && took.lines[3].took == nil && took.lines[4].took == [:])
        #expect(took.alike == [[0, 2], [1, 3]] && took.inNoPart.messages == 2 && took.nested.who.first?.kind == .workflow && took.running == 1 && took.session?.requests == 21 && took.held?.took == 8.4)
    }

    /// Another version, a word that this build does not know, a place that is no line's, and texts that are not of one estimate.
    @Test(arguments: [
        ("\"v\": 1", "\"v\": 2"), ("\"opus\": 5.6", "\"sonata\": 5.6"), ("\"effort\": \"high\"", "\"effort\": \"extreme\""), ("\"who\": \"ownWork\"", "\"who\": \"somebody\""),
        ("\"again\": 0", "\"again\": 5"), ("\"low\": 0.3", "\"low\": 4"), ("\"lowest\": 0", "\"lowest\": 3"),
    ])
    func `a said that this build cannot read is no row`(from: String, to: String) {
        #expect(Self.said.contains(from) && Self.row(Self.said.replacingOccurrences(of: from, with: to)) == nil)
    }

    @Test(arguments: [("\"v\": 1", "\"v\": 2"), ("\"haiku\": 0.05", "\"sonata\": 0.05"), ("\"kind\": \"workflow\"", "\"kind\": \"swarm\""), ("[1, 3]", "[1, 5]"), ("{\"place\": 3}, ", "")])
    func `nor is one with a took that it cannot read`(from: String, to: String) {
        #expect(Self.took.contains(from) && Self.row(Self.said, Self.took.replacingOccurrences(of: from, with: to)) == nil)
    }

    // MARK: - What is in neither

    /// Every text that a layout can hold is a bird here, and none is in either text. The type that no run on record has is a bird too. The other is
    /// Claude Code's own word, and settling takes that out as well.
    @Test func `no word of the layout is kept, and no type once it is settled`() throws {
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
        for (place, type) in ["reviewer", "looker", nil].enumerated() { world.launch("n\(place)", taking: 1, at: 1, type: type) }
        // Two of no part that differ by their type alone.
        world.launch("max one", taking: 1, at: 1, "claude-opus-5-6", "max", type: "reviewer")
        world.launch("max two", taking: 1, at: 1, "claude-opus-5-6", "max", type: "looker")
        let account = world.account(kept, at: 60), row = try #require(Self.row(kept.json, account.json))
        #expect(row.said == kept && row.took == account)
        for word in ["kestrel", "osprey", "plover", "bittern", "curlew", "dunlin", "godwit", "jackdaw", "lapwing", "egret", "heron", "merlin", "nightjar", "oriole", "pipit",
                     "redshank", "siskin", "turnstone", "whimbrel", "wryneck", "yellowhammer", "/w"] {
            #expect(!kept.json.contains(word) && !account.json.contains(word), "\(word) is kept")
        }
        #expect(kept.lines.map { $0.agents?.type } == [nil, "reviewer", nil, nil, nil])
        #expect(kept.lines[1].agents?.family == .opus && kept.lines[1].agents?.effort == .high)
        #expect(kept.lines[2].agents?.again == 0 && kept.lines[1].agents.map { [$0.lowest, $0.highest] } == [0, 3])
        #expect(kept.lines[1].agents?.isKnown == false && kept.lines[2].agents?.isKnown == true)
        #expect(kept.lines[3].who == .ownWork && kept.lines[4].who == .ownTurns)

        #expect(row.saidJSON.contains("reviewer") && row.tookJSON!.contains("looker") && account.inNoPart.who.map(\.agents) == [1, 1])
        let settled = row.settled()
        #expect(settled.isSettled && settled.loop == nil && !settled.saidJSON.contains("type") && !settled.tookJSON!.contains("type"))
        #expect(settled.took?.inNoPart.who.map(\.agents) == [2])
    }

    // MARK: - What the session did itself

    /// The turn that asked had made 14 requests and 0.82 units by then, and in the end 30 and 2. A turn after it made 5 and 0.5, and one that began 50 seconds after the
    /// last agent ended, at 6, 2 and 0.1. What began two minutes after that is no part of it: 37 − 14 = 23 requests and 2.6 − 0.82 = 1.78 units.
    @Test func `what the session did is its turns until the work ended, less what the asking turn had made`() throws {
        func turn(_ id: String, at start: Double, minutes: Double, requests: Int, _ units: Double, outcome: Run.Outcome? = .answer) -> Run {
            EstimateWorld.run(id, "c", .main, .person, parent: nil, "claude-opus-5-6", "high", type: nil, at: start, minutes: minutes, requests: requests, context: (200_000, 220_000),
                              tokens: EstimateWorld.units(units), outcome: outcome, session: nil)
        }
        var world = EstimateWorld.unlearned()
        // One that was never heard to end, long before.
        world.runs += [turn("lost", at: -900, minutes: 5, requests: 3, 0.3, outcome: nil), turn("asking", at: -10, minutes: 10, requests: 14, 0.82, outcome: nil)]
        let kept = try world.kept(EstimateWorld.layout(EstimateWorld.builders(1)))
        #expect(kept.asked?.requests == 14 && isNear(kept.asked?.units?[.opus] ?? 0, 0.82))
        world.runs[world.runs.endIndex - 1] = turn("asking", at: -10, minutes: 12, requests: 30, 2)
        world.launch("one", taking: 1, at: 1)
        world.runs += [turn("next", at: 3, minutes: 1, requests: 5, 0.5), turn("report", at: 6.8, minutes: 1, requests: 2, 0.1), turn("another", at: 8, minutes: 1, requests: 9, 9)]
        let session = try #require(world.account(kept, at: 30).session)
        #expect(session.requests == 23 && isNear(session.took?[.opus] ?? 0, 1.78))
        // Its moment has no open turn when none is on record.
        #expect(try EstimateWorld.unlearned().kept(EstimateWorld.layout(EstimateWorld.builders(1))).asked == nil)
    }

    // MARK: - The account of a settled one

    /// Nothing of the runs is here. Of seven builders five ran, the scouts and the checkers cannot be told from each other, nor can the two lines at max, one agent
    /// still ran, and what the session did in its own turns is not known. A point of Personal's week is 5 units, so by hand: said 5 + 1 + 1 + 0.5 + 0.5 + 0.35 = 8.35 units are 1.67
    /// percent, from 0.5 to 5.3 at 0.3 to 3.2 times; taken 4 + 1 + 0.5 + 0.5 + 0.5 + 0.35 + 0.05 = 6.9 are 1.38.
    @Test func `the account is printed from the two texts alone`() throws {
        func agents(_ family: String, _ effort: String, _ count: Int, _ likely: Double) -> String {
            #"{"who": "agents", "family": "\#(family)", "effort": "\#(effort)", "kind": "subagent", "lowest": \#(count), "highest": \#(count), "isKnown": true, "likely": {"opus": \#(likely)}}"#
        }
        let lines = [agents("opus", "high", 7, 5), agents("opus", "low", 2, 1), agents("opus", "low", 1, 1), agents("opus", "max", 1, 0.5), agents("opus", "max", 1, 0.5)].joined(separator: ", ")
        let said = #"{"v": 1, "level": 1, "low": 0.3, "high": 3.2, "lines": ["# + lines
            + #", {"who": "ownTurns", "likely": {"opus": 1.3}, "requests": 16}, {"who": "askedLater", "likely": {"opus": 0.35}}]}"#
        let took = #"""
            {"v": 1, "endedAt": 1798470120, "lines": [
              {"place": 0, "ran": 5, "took": {"opus": 4}, "each": [0.8, 0.8, 0.8, 0.8], "stopped": 1}, {"place": 1, "ran": 2, "took": {"opus": 1}, "each": [0.5, 0.5]},
              {"place": 2, "ran": 1, "took": {"opus": 0.5}, "each": [0.5]}, {"place": 3, "ran": 1, "took": {"opus": 0.5}, "each": [0.5]}, {"place": 4, "ran": 1, "took": {"opus": 0.5}, "each": [0.5]},
              {"place": 5}, {"place": 6, "took": {"opus": 0.35}, "messages": 3}],
             "alike": [[1, 2], [3, 4]], "inNoPart": {"took": {"opus": 0.05}, "messages": 2},
             "nested": {"took": {"opus": 0.5}, "who": [{"family": "opus", "effort": "high", "kind": "subagent", "agents": 1}]},
             "other": {"from": 1798480800, "who": [{"family": "opus", "effort": "high", "kind": "subagent", "agents": 2}]}, "running": 1}
            """#
        let world = EstimateWorld.unlearned(), row = try #require(Self.row(said, took, loop: nil))
        #expect(EstimateReadingText.text(row, layout: nil, on: world.shown(at: EstimateWorld.time(1440))) == """
        QotaFolio's account of the estimate of Mon 28 Dec 14:02 (Europe/London), at Tue 29 Dec 14:02.

        On Personal's week it took 1.4% without part 2, which is not known. Without it the estimate was about 1.7% (0.5 to 5%), so it ended inside its range.
        Beside it, agents that these agents launched took 0.1%, which the estimate did not count.

                                                 estimated    took
          Part 1, 7 Opus agents at high          1%           0.8%          5 of 7 ran
          Part 2, this session's own turns       0.3%         not known
          Part 3, 2 Opus agents at low           0.2%         0.2%
          Part 4, 1 Opus agent at low            0.2%         0.1%
          Part 5, 1 Opus agent at max            0.1%         0.1%
          Part 6, 1 Opus agent at max            0.1%         0.1%
          Part 7, what agents are asked later    0.1%         0.1%          3 messages
          In no part                             none         under 0.1%    2 messages to agents of the work

        1 agent still ran when this was last worked out, and is counted as far as it was heard.
        Of part 1: 1 was stopped or failed, and what it took is counted here.
        Parts 3 and 4 are alike in model, effort and type, so which agent was of which is taken from the order they began.
        Parts 5 and 6 are alike in model, effort and type, so which agent was of which is taken from the order they began.
        2 Opus agents at high began from Mon 28 Dec 18:00 on, after an hour in which nothing of it ran, and no part was short of them. They are taken as other work.
        The conversation that asked did not say that its work was over before this estimate was finished with.
        """)
    }

    /// One that nobody was launched for has no took. It is settled three days on.
    @Test func `one that nobody was launched for says so`() throws {
        let row = try #require(Self.row(Self.said, nil, loop: nil)), said = EstimateReadingText.text(row, layout: nil, on: EstimateWorld.unlearned().shown(at: EstimateWorld.time(4400)))
        #expect(said.contains("\n\nNo agent was launched for this estimate.\n\n") && said.contains("none of 7 ran"))
        #expect(said.hasSuffix("The conversation that asked did not say that its work was over before this estimate was finished with."))
    }
}
