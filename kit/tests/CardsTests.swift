import Foundation
import Kit
import Testing

/// The cards of `recordings/room/three-levels/`, read after the mod's own posts. `RoomContractTests` says the
/// stand-in's script. Every expected value is worked out by hand from that script and the posts: each context is
/// about 1% of a window of a million tokens and rounds to 1%, plenty; the failing one's was never measured.
@Suite("The cards of a recorded session")
struct CardsTests {
    static let lead: Int32 = 1000

    static func cards(after n: Int) throws -> [Card] {
        let posts = try RoomContractTests.recorded()
        var room = Room()
        for post in posts[..<n] { _ = room.take(post.body, from: post.pid, at: post.at) }
        return room.cards(for: [4242, Self.lead], at: posts[n - 1].at).cards
    }

    static let opus = Label("opus", "medium"), sonnet = Label("sonnet", "low"), haiku = Label("haiku", "low")
    static let onePercent = ContextLevel(percent: 1, band: .plenty)

    @Test("Three levels deep at work: the main loop has no card, and its agent holds its agents, each with its newest unit")
    func deep() throws {
        // The 18th post is the last while the leaf runs its Bash call.
        let cards = try Self.cards(after: 18)
        #expect(cards.map(\.name) == ["chain level one"])
        let one = try #require(cards.first)
        #expect(one.key == "session-1/a8ee8623c4cb0b3b8")
        #expect(one.label == Self.opus && one.context == Self.onePercent && one.state == .working)
        #expect(one.transcript == [
            .notice(text: "from lead: QF-DEPTH 2", count: 1),
            .prose(sentences: ["Level 1 speaking before it launches."], newest: true),
            .action(Action("Launched", .text("1 agent"))),
        ])
        let two = try #require(one.family)
        #expect(two.label == Self.sonnet && two.finished == 0)
        #expect(two.agents.map(\.name) == ["chain level two"])
        let level2 = try #require(two.agents.first)
        #expect(level2.label == nil && level2.state == .working && level2.context == Self.onePercent)
        #expect(level2.newest == .action(Action("Launched", .text("1 agent"))))
        let three = try #require(level2.family)
        #expect(three.label == Self.haiku)
        let level3 = try #require(three.agents.first)
        #expect(level3.name == "chain level three" && level3.label == nil && level3.family == nil)
        // The stand-in's Bash description starts in lower case, so it reads as a raw command.
        #expect(level3.newest == .action(Action("$", .command("leaf echo after a second"), running: true)))
    }

    /// After the 32nd post: chain level one finished at 14:09:43.361, the quick leaf has written five of its eight lines,
    /// the slow sleeper runs its three seconds of sleep, and the failing one failed at 14:09:43.399 and left Claude
    /// Code's list.
    @Test("Mid-fan: a finished card keeps its family as a count, prose being written is the newest, and a failure says its reason")
    func fan() throws {
        let cards = try Self.cards(after: 32)
        #expect(cards.map(\.name) == ["chain level one", "fan quick leaf", "fan slow sleeper", "fan failing one"])
        #expect(cards.map(\.state) == [.finished, .working, .working, .failed(reason: "API Error: 400 QF stand-in refuses this request on purpose")])
        #expect(cards[0].family?.agents == [] && cards[0].family?.finished == 1)
        #expect(cards[0].transcript == [
            .notice(text: "from lead: QF-DEPTH 2", count: 1),
            .prose(sentences: ["Level 1 speaking before it launches."], newest: false),
            .action(Action("Launched", .text("1 agent"))),
            .notice(text: "chain level two finished: LEVEL-2-FINAL child said:", count: 1),
            .prose(sentences: ["LEVEL-1-FINAL child said:"], newest: true),
        ])
        #expect(cards[1].label == Label("haiku", "high") && cards[1].context == Self.onePercent)
        #expect(cards[1].transcript == [
            .notice(text: "from lead: QF-LEAF", count: 1),
            .prose(sentences: ["Leaf line 0.", "Leaf line 1.", "Leaf line 2.", "Leaf line 3.", "Leaf line 4."], newest: true),
        ])
        #expect(cards[2].transcript == [
            .notice(text: "from lead: QF-SLOW 3", count: 1),
            .prose(sentences: ["Sleeping."], newest: true),
            .action(Action("$", .command("slow sleep 3 seconds"), running: true)),
        ])
        #expect(cards[3].label == Label("opus", nil) && cards[3].context == nil && cards[3].family == nil)
        #expect(cards[3].transcript == [.notice(text: "from lead: QF-FAIL", count: 1)])
    }

    /// The 24th post says the failing one failed, and only the 25th says why.
    @Test("A failure the Room has not been told the reason of yet says Failed with no reason")
    func failedBeforeItsReason() throws {
        let cards = try Self.cards(after: 24)
        #expect(cards.last?.state == .failed(reason: nil))
    }

    @Test("After the last post: four cards, every one ended, the leaf's tool call with its count and its answer the newest prose")
    func end() throws {
        let cards = try Self.cards(after: 46)
        #expect(Array(cards.map(\.state).dropLast()) == [.finished, .finished, .finished])
        #expect(cards[1].context == Self.onePercent)
        #expect(cards[1].transcript == [
            .notice(text: "from lead: QF-LEAF", count: 1),
            .prose(sentences: (0...7).map { "Leaf line \($0)." }, newest: false),
            .action(Action("$", .command("leaf echo after a second"), result: "1 line")),
            .prose(sentences: ["LEAF-FINAL-ANSWER the leaf finished its tool call."], newest: true),
        ])
    }

    @Test("The JSON of a failed card is the page's contract, keys sorted, a reason the Room said and no context or effort it did not")
    func json() throws {
        let posts = try RoomContractTests.recorded()
        var room = Room()
        // Only the main loop and the failing one, so the room holds one card. The 25th post is the first with its reason.
        for post in posts[..<25] {
            var body = post.body
            body.agents = body.agents.filter { $0.id == "ac3fd94f52d474c84" || $0.id == "main" }
            _ = room.take(body, from: post.pid, at: post.at)
        }
        #expect(room.cards(for: [Self.lead], at: posts[24].at).json() == #"""
            {"cards":[{"failure":{"reason":"API Error: 400 QF stand-in refuses this request on purpose","word":"Failed"},\#
            "key":"session-1/ac3fd94f52d474c84","model":"opus","name":"fan failing one","rightToLeft":false,"state":"failed",\#
            "transcript":[{"count":1,"kind":"notice","text":"from lead: QF-FAIL"}]}]}
            """#)
    }

    @Test("A process with no seat in the Room has no cards")
    func noSeat() throws {
        let posts = try RoomContractTests.recorded()
        var room = Room()
        for post in posts { _ = room.take(post.body, from: post.pid, at: post.at) }
        #expect(room.cards(for: [4242], at: posts[45].at).cards.isEmpty)
    }
}
