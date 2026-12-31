import Foundation
import Kit
import Testing

/// What a layout without sizes is answered with. The units of the past agents are chosen, so each figure is worked by hand.
@Suite("What the lines of a layout are measured against")
struct YardstickTests {
    static func line(_ id: String, _ count: Int, _ more: String = "", model: String = "opus", effort: String = "high", does: String = "builds one story") -> String {
        #"{"id": "\#(id)", "does": "\#(does)", "agents": {"model": "\#(model)", "effort": "\#(effort)", "count": {"counted": \#(count)}\#(more)}}"#
    }

    /// Opus at high: ten of no type, the first of 5.5 units and nine of 0.5, then ten auditors, five of 0.5, four of 1 and one of 3.5. Either ten took 10 units, so the usual agent is 1,
    /// and the usual auditor (10 + 10 × 1) / 20 = 1 too. Six at low took 0.2 and 0.4 three times each. Three auditors launched four Haiku agents of 2.5 units: 10.
    static func world() -> EstimateWorld {
        var world = EstimateWorld()
        for units in [5.5] + Array(repeating: 0.5, count: 9) { world.agents(1, taking: units) }
        for units in Array(repeating: 0.5, count: 5) + [1, 1, 1, 1, 3.5] { world.agents(1, taking: units, type: "auditor") }
        for units in [0.2, 0.2, 0.2, 0.4, 0.4, 0.4] { world.agents(1, taking: units, "low") }
        for (place, parent) in ["a10", "a10", "a11", "a12"].enumerated() { world.launch("h\(place)", taking: 2.5, at: Double(place - 1000), "claude-haiku-5-5", by: parent) }
        world.files = ["/w": .folder(["/w/01.md": 400, "/w/later.md": 400]), "/w/01.md": .file(bytes: 400)]
        return world
    }

    /// Of the twenty at high fourteen took 0.5, four 1, one 3.5 and one 5.5. Their tenth is place 1.5, the quarter 4.5 and the middle 9.5, all 0.5. The three quarters are place 14.5, 1, and the ninetieth
    /// 17.5, half-way from 1 to 3.5 on the logarithms: √3.5 = 1.87. Of the ten auditors the tenth and the quarter are 0.5, the middle is place 4.5, from 0.5 to 1: 0.71, then 7, 1, and 8.5, 1.87.
    /// All twenty made 20 requests, by which the session's own part is measured.
    /// At low the usual agent is (1.8 + 10 / 3.24) / 16 = 0.3054, so 0.2 is 0.65 of it and 0.4 is 1.31, and between them is 0.93.
    @Test func `a made-up record, whole`() throws {
        let back = #"{"id": "sent back", "does": "corrects", "agents": {"model": "opus", "effort": "high", "count": {"counted": 2}, "again": "builders"}}"#
        let layout = try EstimateWorld.layout(
            Self.line("builders", 7, #", "briefs": [{"path": "/w/01.md"}]"#), Self.line("auditors", 2, #", "type": "auditor""#), #"{"id": "landing", "does": "lands it", "session": {}}"#, back,
            Self.line("scouts", 3, effort: "low"), Self.line("helpers", 2, model: "haiku"), more: #""source": ["/w"], "#)
        let brief = "in 20 requests and 6 minutes, on a brief of 4,000 characters", requests = "20 requests in 6 minutes, on a brief of 4,000 characters"
        func past(_ took: [String], _ type: String = "") -> String { took.map { "  - \(type)took \($0) \(brief)" }.joined(separator: "\n") }
        let auditors = ["3.5", "1", "1", "1", "1", "0.5", "0.5", "0.5", "0.5", "0.5"]
        #expect(Self.world().yardsticks(layout) == """
        The layout is read: 6 lines, and no size on any. Here is what each is measured against, from this person's own record. A size says what one takes against the usual one, and past agents are said the same way. When the whole layout is handed over again with one on every line but "sent back", the answer is the estimate.

        Files under source that no line names: /w/later.md.

        "builders", against your usual Opus agent at high. The latest 20: a tenth took under 0.5 of it, a quarter under 0.5, half under 0.5, a quarter over 1, a tenth over 1.9.
          Past ones at high, the latest first, and the largest of the 20 last:
        \(past(auditors, "of type auditor, "))
        \(past(["0.5", "5.5"]))

        "auditors", against your usual Opus agent at high of type auditor. The latest 10 of that type: a tenth took under 0.5 of it, a quarter under 0.5, half under 0.7, a quarter over 1, a tenth over 1.9.
          3 of the latest 10 of type auditor launched agents of their own, which took about as much as what those 10 took. A size is of the agent's own turns, so what it launches is a line of its own, with "to".
          Past ones of that type at high, the latest first:
        \(past(auditors))

        "landing", which this session does itself, against the requests of your usual Opus agent at high, about 20. The latest 20 each made about 1 of that.
          Past ones at high, the latest first:
        \(Array(repeating: "  - of type auditor, made 1 of it: \(requests)", count: 10).joined(separator: "\n"))
          - made 1 of it: \(requests)
          - made 1 of it: \(requests)

        "scouts", against your usual Opus agent at low. You have run 6 at low, so this leans on your 20 at high, moved by 2 usual steps between efforts. The latest 6 took from 0.7 to 1.3 of it, and half under 0.9.
          Past ones at low, the latest first:
        \(past(["1.3", "1.3", "1.3", "0.7", "0.7", "0.7"]))

        "helpers", against your usual Haiku agent at high. Fewer than five Haiku agents are on record, so nothing can be shown. A size is still written.
        """)
    }

    /// Ten at high took 0.8036 units, and one of the older table, which says no requests and no brief, took 1 in 10 minutes: 9.036 / 11 = 0.8215. None ran at max, two steps up, so the
    /// usual agent there is 0.8215 × 3.24 = 2.6615: 0.8036 is 0.30 of it, and 1 is 0.38.
    @Test func `an effort that nobody ran at shows the model at every effort`() throws {
        var world = EstimateWorld.worked()
        world.rows.append(LadderTests.row("old", 1))
        let said = try #require(world.yardsticks(EstimateWorld.layout(Self.line("builders", 1, #", "type": "reviewer""#, effort: "max"))))
        #expect(said.contains("You have run none at max, so this leans on your 11 at high, moved by 2 usual steps between efforts. The latest 11 at every effort: a tenth took under 0.3 of it,"))
        #expect(said.contains("\n  Past ones at every effort, the latest first:\n  - took 0.4 at high in 10 minutes\n  - took 0.3 at high in 20 requests and 6 minutes, on a brief of 4,000 characters\n"))
    }

    /// Five agents at high made 10 requests and five 30, and took the same: 20 is usual, and they are 0.5 and 1.5 of it. Half of them lie under √0.75 = 0.87. None ran at max, where a usual
    /// agent takes 1.8² times as much and makes no more requests, so by what they took all ten would read as 0.3.
    @Test func `what the session does itself is measured by requests`() throws {
        var world = EstimateWorld()
        world.agents(5, requests: 10)
        world.agents(5, requests: 30)
        world.session = CallingSession(model: "claude-opus-5-6", effort: .max, context: 200_000)
        let said = try #require(world.yardsticks(EstimateWorld.layout(Self.landing)))
        #expect(said.contains(#"""
        "landing", which this session does itself, against the requests of your usual Opus agent at max. You have run none at max, so its requests are those of your 10 at high: about 20 requests. The latest 10 at every effort: a tenth made under 0.5 of that, a quarter under 0.5, half under 0.9, a quarter over 1.5, a tenth over 1.5.
          Past ones at every effort, the latest first:
          - made 1.5 of it at high: 30 requests in 6 minutes, on a brief of 4,000 characters
        """#))
    }

    /// No Fable agent is on record, so ten Opus agents stand in. A later one of the older table says no requests.
    @Test func `requests of every model's agents, and one that says none`() throws {
        var world = EstimateWorld()
        world.agents(10)
        world.rows.append(LadderTests.row("old", 1))
        world.session = CallingSession(model: "claude-fable-5-2", effort: .high, context: 200_000)
        #expect(try #require(world.yardsticks(EstimateWorld.layout(Self.landing))).contains(#"""
        "landing", which this session does itself, against the requests of your usual Fable agent at high. Fewer than five Fable agents of yours have their requests on record, so its requests are those of agents of every model. Such an agent makes about 20 requests. The latest 10 of every model that have their requests on record each made about 1 of that.
          Past ones of every model at high, the latest first:
          - made 1 of it on Opus: 20 requests in 6 minutes, on a brief of 4,000 characters
        """#))
        #expect(try #require(EstimateWorld().yardsticks(EstimateWorld.layout(Self.landing))).hasSuffix(
            #""landing", which this session does itself, against the requests of your usual Opus agent at high. Fewer than five agents have their requests on record, so nothing can be shown. A size is still written."#))
    }

    /// Ten auditors are on record on Opus, and three launched others: 10 units, as much as the ten took. On Haiku there are four agents, and in a pane no auditor.
    @Test func `what a type launches is said once, by the first line that has it`() throws {
        let auditors = Self.line("auditors", 2, #", "type": "auditor""#)
        let haiku = try #require(Self.world().yardsticks(EstimateWorld.layout(Self.line("helpers", 2, #", "type": "auditor""#, model: "haiku"), auditors)))
        #expect(haiku.contains(#"""
        "helpers", against your usual Haiku agent at high. Fewer than five Haiku agents are on record, so nothing can be shown. A size is still written.
          3 of the latest 10 of type auditor, on any model, launched agents of their own, which took about as much as what those 10 took. A size is of the agent's own turns, so what it launches is a line of its own, with "to".
        """#))
        #expect(haiku.components(separatedBy: " launched agents of their own").count == 2)
        let pane = try #require(Self.world().yardsticks(EstimateWorld.layout(Self.line("lead", 1, #", "type": "auditor", "kind": "pane""#), auditors)))
        #expect(pane.contains("\n  3 of the latest 10 of type auditor launched agents of their own,"))
    }

    /// The ten of the record went out at once. Of type reviewer there are none, and ten that launched nobody.
    @Test func `one stretch of work, and a type that is not on record or launches none`() throws {
        var world = EstimateWorld.unlearned()
        let layout = try EstimateWorld.layout(Self.line("builders", 1, #", "type": "reviewer""#))
        let said = try #require(world.yardsticks(layout))
        #expect(said.contains(#""builders", against your usual Opus agent at high. None of type reviewer is on record at high. The latest 10 each took about 1 of it."#))
        #expect(said.contains("\n  All of those 10 came from one stretch of work.\n"))
        world.agents(10, type: "reviewer")
        #expect(try #require(world.yardsticks(layout)).contains("\n  None of the latest 10 of type reviewer launched any.\n"))
    }

    @Test func `with no session known what is on its model is not shown`() throws {
        var world = EstimateWorld.worked()
        world.session = nil
        #expect(try #require(world.yardsticks(EstimateWorld.layout(Self.line("checkers", 2, model: "session")))).hasSuffix(
            #""checkers" takes its model or its effort from this session, and the model, effort or context of the session that asks is not known, so nothing can be shown. A size is still written."#))
    }

    // MARK: - Sizes on some lines

    static let landing = #"{"id": "landing", "does": "lands it", "session": {}}"#
    static func back(_ more: String = "") -> String { line("sent back", 7, #", "again": "builders""# + more) }

    /// No size is asked of messages, and they can say one.
    @Test func `messages with a size among lines without, and without among lines with`() throws {
        let world = EstimateWorld.worked(), builders = Self.line("builders", 7), reviewer = Self.line("reviewer", 1)
        #expect(try #require(world.yardsticks(EstimateWorld.layout(builders, Self.back(EstimateWorld.size(6))))).hasPrefix(#"The layout is read: 2 lines, and no size on any but "sent back". Here is"#))
        #expect(try world.yardsticks(EstimateWorld.layout(Self.first[0], reviewer, Self.back()))
            == #"No size on "reviewer", and there is one on the others but "sent back". Every line has a size, but for an again line, or none has."#)
    }

    /// The reviewer has no size in the first either, and two layouts are set beside each other only when both say sizes throughout.
    @Test func `messages that stand, and a first that lacks a size`() throws {
        let first = try EstimateWorld.layout(Self.first[0], Self.line("reviewer", 1), Self.back(EstimateWorld.size(6)))
        let said = try #require(EstimateWorld.worked().yardsticks(EstimateWorld.layout(Self.line("builders", 7), Self.line("reviewer", 1), Self.back()), beside: first))
        #expect(said.hasPrefix(#"The layout is read: 3 lines. "builders" and "sent back" stand as they did, where the first says sizes of 1.4 and 6. "reviewer" has none in the first either, and it has no size yet."#))
        #expect(said.contains(#"with one on it too, and on "reviewer" in the first, the answer sets the two beside each other."#))
    }

    @Test func `sizes on some lines and not on others`() throws {
        let mixed = try EstimateWorld.layout(Self.line("builders", 7, EstimateWorld.size(1.4)), Self.line("reviewer", 1))
        #expect(EstimateWorld.worked().yardsticks(mixed) == #"No size on "reviewer", and there is one on the others. Every line has a size, but for an again line, or none has."#)
        // A layout with no size has none to give, so what it is changed to is read as if it stood alone.
        let none = try EstimateWorld.layout(Self.line("builders", 7), Self.line("reviewer", 1))
        #expect(EstimateWorld.worked().yardsticks(mixed, beside: none)?.hasPrefix(#"No size on "reviewer""#) == true)
        #expect(EstimateWorld.worked().yardsticks(none, beside: none)?.hasPrefix("The layout is read: 2 lines, and no size on any.") == true)
        #expect(EstimateWorld.worked().yardsticks(try EstimateWorld.layout(Self.line("builders", 7, EstimateWorld.size(1.4)))) == nil)
    }

    static let first = [line("builders", 7, EstimateWorld.size(1.4)), line("reviewer", 1, EstimateWorld.size(1))]

    /// The builders are the session's model by another name. Three reviewers are other work than one.
    @Test func `a changed plan with a line that stands, a new one and one whose count changed`() throws {
        let changed = try EstimateWorld.layout(Self.line("builders", 7, model: "session"), Self.line("joiner", 1), Self.line("reviewer", 3))
        let said = try #require(EstimateWorld.worked().yardsticks(changed, beside: EstimateWorld.layout(Self.first[0], Self.first[1])))
        #expect(said.hasPrefix(#"""
        The layout is read: 3 lines. "builders" stands as it did, where the first says a size of 1.4. "joiner" is new and "reviewer" has changed, and they have no size yet. Here is what they are measured against, from this person's own record. A size says what one takes against the usual one, and past agents are said the same way. When the whole layout is handed over again beside the first, with one on them too, the answer sets the two beside each other.

        "joiner" and "reviewer", against your usual Opus agent at high. The latest 10 each took about 1 of it.
        """#))
    }

    /// What a line does, its type, its briefs or its effort: each makes it another line. When every line is as it was, the two are priced.
    @Test(arguments: [
        (line("builders", 7), false), (line("builders", 7, does: "builds two stories"), true), (line("builders", 7, #", "type": "reviewer""#), true),
        (line("builders", 7, #", "briefs": [{"text": "Draw."}]"#), true), (line("builders", 7, effort: "max"), true), (line("builders", 7, #", "kind": "workflow""#), true),
    ])
    func `a line stands only when it is as it was`(line: String, hasChanged: Bool) throws {
        let said = try EstimateWorld.worked().yardsticks(EstimateWorld.layout(line, Self.line("reviewer", 1)), beside: EstimateWorld.layout(Self.first[0], Self.first[1]))
        #expect((said != nil) == hasChanged)
        #expect(said?.contains(#""reviewer" stands as it did, where the first says a size of 1. "builders" has changed, and it has no size yet."#) ?? true)
    }

    /// Nothing says the 0.8 that is allowed for a size, or a share of a limit.
    @Test func `it says no percent, no amount of work and nothing of what is allowed for a size`() throws {
        let said = try #require(Self.world().yardsticks(EstimateWorld.layout(Self.line("builders", 7), #"{"id": "landing", "does": "lands it", "session": {}}"#)))
        for word in ["%", "$", "dollar", "0.8", "ran high"] { #expect(!said.contains(word), "\(word)") }
    }
}
