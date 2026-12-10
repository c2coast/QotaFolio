import Foundation
import Kit
import Testing

/// What a card says of its agent, and of the agents inside it, rule by rule, on posts written by hand. Each
/// expected value is worked out by hand from the rule in `Cards.swift`.
@Suite("A card's head and its family")
struct CardRulesTests {
    typealias H = Hand

    @Test("The name is the name, else the description, else the type, else agent, as plain text; two equal names are numbered")
    func names() {
        let cards = H.cards(
            H.agent("a1", name: "Reviewer", description: "Review the hub", started: 1),
            H.agent("a2", description: "Fix `parse` in **Said**", started: 2),
            H.agent("a3", description: nil, type: "Explore", started: 3),
            H.agent("a4", description: nil, type: nil, started: 4),
            H.agent("a5", description: "Probe the hub", started: 5),
            H.agent("a6", description: "Probe the hub", started: 6))
        #expect(cards.map(\.name) == ["Reviewer", "Fix parse in Said", "Explore", "agent", "Probe the hub (1)", "Probe the hub (2)"])
    }

    @Test("The model is its family word, an id not Claude's stays whole, and no model is model unknown")
    func labels() {
        let cards = H.cards(
            H.agent("a1", model: "claude-opus-5-5-20261001", effort: "xhigh", started: 1),
            H.agent("a2", model: "claude-sonnet-5-5[1m]", started: 2),
            H.agent("a3", model: "gpt-5.5-codex", effort: "high", started: 3),
            H.agent("a4", model: nil, effort: nil, started: 4))
        #expect(cards.map(\.label) == [Label("opus", "xhigh"), Label("sonnet", "low"), Label("gpt-5.5-codex", "high"), Label("model unknown", nil)])
    }

    @Test("The context is a rounded percent, and its band comes from the number shown")
    func context() {
        let cards = H.cards(
            H.agent("a1", tokens: 494_999, started: 1), H.agent("a2", tokens: 495_000, started: 2),
            H.agent("a3", tokens: 794_999, started: 3), H.agent("a4", tokens: 795_000, started: 4),
            H.agent("a5", tokens: 1_200_000, started: 5), H.agent("a6", tokens: 30_000, window: nil, started: 6),
            H.agent("a7", tokens: nil, started: 7))
        #expect(cards.map(\.context) == [
            ContextLevel(percent: 49, band: .plenty), ContextLevel(percent: 50, band: .low), ContextLevel(percent: 79, band: .low),
            ContextLevel(percent: 80, band: .nearlyGone), ContextLevel(percent: 120, band: .nearlyGone), nil, nil,
        ])
    }

    @Test("Failed says its reason, stopped by hand says Stopped with none, and idle is idle only while none of its own works")
    func states() {
        let cards = H.cards(
            H.agent("a1", status: "failed", phase: "ended", failure: "Tool budget exceeded", started: 1),
            H.agent("a2", status: "stopped", phase: "ended", failure: "killed by the person", started: 2),
            H.agent("a3", status: "idle", phase: "idle", started: 3),
            H.agent("a4", status: "idle", phase: "idle", started: 4),
            H.agent("k1", parent: "a4", started: 5))
        #expect(cards.map(\.state) == [.failed(reason: "Tool budget exceeded"), .stopped, .idle, .working])
        let json = H.room([H.agent("a2", status: "stopped", phase: "ended", failure: "killed by the person")]).cards(for: [7], at: H.at(60)).json()
        #expect(json.contains(#""failure":{"word":"Stopped"},"key":"hand/a2""#))
    }

    @Test("A family says the label most of it runs on once, keeps start order, folds the finished into a count and keeps the failed")
    func family() throws {
        let cards = H.cards(
            H.agent("p1", started: 1),
            H.agent("k1", parent: "p1", description: "Review the cart page", started: 2),
            H.agent("k2", parent: "p1", description: "Review the checkout page", status: "finished", phase: "ended", started: 3),
            H.agent("k3", parent: "p1", description: "Review the account page", model: "claude-opus-5-5", effort: "high", started: 4),
            H.agent("k4", parent: "p1", description: "Review the basket page", status: "failed", phase: "ended", failure: "No basket", started: 5))
        let family = try #require(cards.first?.family)
        #expect(family.label == Label("sonnet", "low") && family.finished == 1)
        #expect(family.agents.map(\.name) == ["cart", "account", "basket"])
        #expect(family.agents.map(\.label) == [nil, Label("opus", "high"), nil])
        #expect(family.agents.map(\.state) == [.working, .working, .failed(reason: "No basket")])
        #expect(family.agents.map(\.key) == ["hand/k1", "hand/k3", "hand/k4"])
    }

    @Test("A tie between labels goes to the agent that started first")
    func tie() throws {
        let cards = H.cards(
            H.agent("p1", started: 1),
            H.agent("k1", parent: "p1", model: "claude-opus-5-5", effort: "high", started: 2),
            H.agent("k2", parent: "p1", started: 3))
        let family = try #require(cards.first?.family)
        #expect(family.label == Label("opus", "high"))
        #expect(family.agents.map(\.label) == [nil, Label("sonnet", "low")])
    }

    @Test("A short name drops the leading verb, the words most siblings share and small words, keeps three, and numbers equal names")
    func shortNames() throws {
        func names(_ descriptions: String...) throws -> [String] {
            let kids = descriptions.enumerated().map { H.agent("k\($0)", parent: "p1", description: $1, started: 2 + $0) }
            return try #require(H.room([H.agent("p1", started: 1)] + kids).cards(for: [7], at: H.at(60)).cards.first?.family).agents.map(\.name)
        }
        #expect(try names("Probe the hub", "Probe the hub") == ["hub 1", "hub 2"])
        // Launched under different names, both come out "cart": their verbs go, and "cart" is shared by more than half.
        #expect(try names("Check the cart", "Review the cart", "Draft the page") == ["cart 1", "cart 2", "page"])
        // Only small words are left: they stay, since a name must say something.
        #expect(try names("Check the", "Check the") == ["the 1", "the 2"])
        #expect(try names("Map the store's five readers and writers") == ["store five readers"])
        #expect(try names("Write: the plan") == ["plan"])
        #expect(try names("Audit checks walls", "Audit checks tokens", "Draft the page") == ["walls", "tokens", "page"])
    }

    @Test("A notice names an agent of its own by its short name, the main loop as lead, and a finished command by the command")
    func whoNotices() throws {
        let lines = [
            H.launched("k1"), H.launched("k2"), H.message(from: "k1", "Half done."), H.ended("k1", "finished", "All good."),
            H.ended("k2", "failed", "failed"), H.message(from: "task", #"Background command "make test" completed (exit code 0)"#),
            H.message(from: "main", "Go on."),
        ]
        let cards = H.cards(
            H.agent("p1", started: 1, lines: lines),
            H.agent("k1", parent: "p1", description: "Review the cart page", status: "finished", phase: "ended", started: 2),
            H.agent("k2", parent: "p1", description: "Review the checkout page", status: "failed", phase: "ended", started: 3))
        let card = try #require(cards.first)
        #expect(card.transcript == [
            .action(Action("Launched", .text("2 agents"))),
            .notice(text: "from cart: Half done.", count: 1),
            .notice(text: "cart finished: All good.", count: 1),
            .notice(text: "checkout failed", count: 1),
            .notice(text: "“make test” finished", count: 1),
            .notice(text: "from lead: Go on.", count: 1),
        ])
        #expect(card.family?.agents.map(\.newest) == [nil])
        // A card that is not of its family is named as its own card says its name: plain text.
        let sibling = H.cards(
            H.agent("p1", started: 1, lines: [H.message(from: "p2", "Ready.")]),
            H.agent("p2", description: "Fix `parse` in **Said**", started: 2))
        #expect(sibling.first?.transcript == [.notice(text: "from Fix parse in Said: Ready.", count: 1)])
    }

    @Test("A name written right to left is marked so, and a name mostly in Latin letters is not")
    func rightToLeft() {
        let json = H.room([H.agent("a1", description: "סקירת הקוד", started: 1), H.agent("a2", description: "Review קוד", started: 2)])
            .cards(for: [7], at: H.at(60)).json()
        #expect(json.contains(#""name":"סקירת הקוד","rightToLeft":true"#))
        #expect(json.contains(#""name":"Review קוד","rightToLeft":false"#))
    }
}
