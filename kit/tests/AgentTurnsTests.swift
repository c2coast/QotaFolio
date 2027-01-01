import Foundation
@testable import Kit
import Testing

/// An agent's turns as the pieces of its work, and what a turn took at the list's price. Every turn is written by hand.
@Suite("An agent's turns on record")
struct AgentTurnsTests {
    static func turn(_ turn: String, _ agent: String, _ kind: Run.Kind, _ opened: Run.Opened, from start: Int) -> Run {
        HandTurn.run(turn, agent, kind, opened: opened, from: start, to: start + 5, requests: 1, context: (10, 10), tokens: [1, 1, 1, 1, 1])
    }

    /// The record gives turns by their end, so these come out of order. The notice of a1's own agent opens t2, which is still of
    /// its launch, and the one that opens t4 is of what the message before it asked.
    @Test func `an agent is its launch and then what each message asked, and a main loop is none`() throws {
        let runs = [
            Self.turn("t4", "a1", .subagent, .report, from: 40), Self.turn("t1", "a1", .subagent, .launch, from: 10), Self.turn("m1", "c1", .main, .person, from: 0),
            Self.turn("t5", "a1", .subagent, .message, from: 50), Self.turn("t3", "a1", .subagent, .message, from: 30), Self.turn("t2", "a1", .subagent, .report, from: 20),
        ]
        let agents = AgentTurns.all(runs)
        let agent = try #require(agents.first)
        #expect(agents.count == 1 && agent.id == "a1" && agent.first.turn == "t1" && !agent.isPane)
        #expect(agent.launch.map(\.turn) == ["t1", "t2"])
        #expect(agent.messages.map { $0.map(\.turn) } == [["t3", "t4"], ["t5"]])
    }

    @Test func `a pane is one piece with all its turns, and an agent whose launch is not on record has an empty one`() {
        let agents = AgentTurns.all([
            Self.turn("p1", "c2", .pane, .launch, from: 0), Self.turn("p2", "c2", .pane, .message, from: 10), Self.turn("p3", "c2", .pane, .person, from: 20),
            Self.turn("t8", "a2", .teammate, .message, from: 5),
        ]).sorted { $0.id < $1.id }
        #expect(agents.map(\.isPane) == [false, true])
        #expect(agents.map { $0.launch.map(\.turn) } == [[], ["p1", "p2", "p3"]])
        #expect(agents.map { $0.messages.map { $0.map(\.turn) } } == [[["t8"]], []])
    }

    /// A million tokens of Opus read afresh are 4. 100,000 of Haiku are 0.01, and of its requests at 50, 100 and 150 thousand tokens of context the
    /// last stands above the line with half of all the tokens, which count five times: 0.01 × (1 + 4 × 0.5).
    @Test func `a turn takes its tokens at the list's price, and a request of Haiku on a tall context five times as much`() throws {
        func run(_ model: String, _ input: Int, _ context: (Int, Int)) -> Run {
            var run = HandTurn.run("t", "a", .subagent, opened: .launch, from: 0, to: 1, requests: 3, context: context, tokens: [input, 0, 0, 0, 0])
            run.model = model
            return run
        }
        let prices = ModelPrices(["claude-opus-5-6", "claude-haiku-5-5-20261015", "claude-opus-9-1", "opus-of-nobody"])
        #expect(prices.units(of: run("claude-opus-5-6", 1_000_000, (50_000, 150_000))) == 4)
        #expect(abs(try #require(prices.units(of: run("claude-haiku-5-5-20261015", 100_000, (50_000, 150_000)))) - 0.03) < 1e-12)
        #expect(prices.family(of: "claude-opus-9-1") == .opus && prices.units(of: run("claude-opus-9-1", 1, (1, 1))) == nil)
        #expect(prices.family(of: "opus-of-nobody") == nil)
    }
}
