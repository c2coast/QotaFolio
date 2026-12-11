@testable import DeckWindow
@testable import Kit
import Testing

/// The step from two values of every session's deck to the events the binding reads. Each expected list is worked out
/// by hand from the two values: what changed, in `next`'s order, and the ends last.
@Suite("What happened between two values of the decks")
struct EventsTests {
    static let a = SessionID("a"), b = SessionID("b")

    /// A session's deck with `agents` working cards.
    static func deck(_ session: String, _ focus: Focus = .unknown, lead: Focus? = nil, agents: Int) -> Deck {
        Deck(session: session, focus: focus, leadFocus: lead, cards: Cards(cards: (0..<agents).map { n in
            Card(key: "\(session)/\(n)", name: "agent \(n)", label: Label("opus", "high"), context: nil, state: .working,
                 transcript: [], family: nil)
        }))
    }

    @Test("A first agent: a known session's cards go from none to some, or a new session comes with cards")
    func firstAgent() {
        #expect(SessionEvent.between([Self.deck("a", agents: 0)], [Self.deck("a", agents: 3)]) == [.firstAgent(Self.a)])
        #expect(SessionEvent.between([], [Self.deck("a", agents: 1)]) == [.firstAgent(Self.a)])
        #expect(SessionEvent.between([Self.deck("a", agents: 1)], [Self.deck("a", agents: 2)]) == [], "a second agent is no event")
    }

    @Test("A focus change is an event of the room's and of the lead's, and a new session that says nothing of its focus gives none")
    func focus() {
        #expect(SessionEvent.between([Self.deck("a", .focused, agents: 2)], [Self.deck("a", .blurred, agents: 2)])
            == [.focus(Self.a, .blurred), .leadFocus(Self.a, .blurred)])
        #expect(SessionEvent.between([], [Self.deck("a", agents: 0)]) == [])
        #expect(SessionEvent.between([], [Self.deck("a", .focused, agents: 0)]) == [.focus(Self.a, .focused), .leadFocus(Self.a, .focused)])
    }

    @Test("A teammate's pane takes the focus from its lead's: the room's focus stays, and the lead's goes")
    func teammateFocus() {
        let lead = Self.deck("a", .focused, agents: 2), mate = Self.deck("a", .focused, lead: .blurred, agents: 2)
        #expect(SessionEvent.between([lead], [mate]) == [.leadFocus(Self.a, .blurred)])
        #expect(SessionEvent.between([mate], [lead]) == [.leadFocus(Self.a, .focused)])
    }

    @Test("The last agent's end: the cards go from some to none, and the session lives on")
    func lastAgent() {
        #expect(SessionEvent.between([Self.deck("a", .focused, agents: 1)], [Self.deck("a", .focused, agents: 0)]) == [.noAgents(Self.a)])
    }

    @Test("A session's end: it is missing from the next value")
    func ended() {
        let last = [Self.deck("a", .focused, agents: 1), Self.deck("b", agents: 0)]
        #expect(SessionEvent.between(last, [Self.deck("b", agents: 0)]) == [.ended(Self.a)])
        #expect(SessionEvent.between(last, []) == [.ended(Self.a), .ended(Self.b)])
    }

    @Test("Two sessions at once: each focus before its first agent, in the value's order")
    func twoSessions() {
        let next = [Self.deck("a", .focused, agents: 2), Self.deck("b", .blurred, agents: 1)]
        #expect(SessionEvent.between([], next)
            == [.focus(Self.a, .focused), .leadFocus(Self.a, .focused), .firstAgent(Self.a), .focus(Self.b, .blurred), .leadFocus(Self.b, .blurred),
                .firstAgent(Self.b)])
        #expect(SessionEvent.between(next, next) == [], "the same value again is no event")
    }

    @Test("One value with a focus, a first agent and an end: the end comes last")
    func together() {
        let last = [Self.deck("a", .blurred, agents: 0), Self.deck("b", .focused, agents: 3)]
        #expect(SessionEvent.between(last, [Self.deck("a", .focused, agents: 1)])
            == [.focus(Self.a, .focused), .leadFocus(Self.a, .focused), .firstAgent(Self.a), .ended(Self.b)])
    }
}
