import DeckWindow
import Foundation
import ITerm2
@testable import Kit
@testable import QotaFolioKit
import Testing

extension ProcessStamp {
    /// The process that runs a session: its id is the session's one letter.
    init(running session: String) { self.init(pid: Int32(session.utf8.first!), started: 1) }
}

extension DeckChoices {
    /// Settings' switch on or off, with no session against it.
    static let on = DeckChoices(byDefault: true), off = DeckChoices(byDefault: false)
    /// Settings' switch on or off, and these sessions against it.
    static func on(but sessions: String...) -> DeckChoices { DeckChoices(byDefault: true, against: Set(sessions.map(ProcessStamp.init(running:)))) }
    static func off(but sessions: String...) -> DeckChoices { DeckChoices(byDefault: false, against: Set(sessions.map(ProcessStamp.init(running:)))) }
}

/// The holder with a Mac written by hand and stand-in Decks that say what they were told. Each expected list is worked
/// out by hand from the values given: which window is iTerm2's front one at each, and which session has agents.
@Suite("The holder of the Decks")
@MainActor
struct HolderTests {
    static let w1 = WindowNumber(101), w2 = WindowNumber(102)

    /// A Deck that never reaches the screen, and says each thing it was told: `show`, `hide`, `close`, `read` for a
    /// read of its pane, and `offer n` with the count of cards.
    final class StandIn: HeldDeck {
        let window: WindowNumber
        let pane: PaneHandle?
        var windowGone: (@MainActor () -> Void)?
        var hidePressed: (@MainActor () -> Void)?
        var said: [String] = []

        init(_ window: WindowNumber, _ pane: PaneHandle? = nil) {
            self.window = window
            self.pane = pane
        }
        func load() async throws {}
        func offer(_ cards: some Encodable & Sendable) { said.append("offer \((cards as? Cards)?.cards.count ?? -1)") }
        func show() { said.append("show") }
        func hide() { said.append("hide") }
        func close() { said.append("close") }
        func readPane() { said.append("read") }
    }

    /// iTerm2 as the test sets it, its panes answered by hand, every Deck the holder made, in order, and the processes
    /// whose Deck a press of a hide button asked the app to turn off.
    @MainActor
    final class Mac {
        var world = World(itermIsActive: true, front: HolderTests.w1)
        var windows: Set<WindowNumber> = [HolderTests.w1, HolderTests.w2]
        let panes = HandFocus()
        var made: [StandIn] = []
        var hidden: [ProcessStamp] = []

        func holder() -> DeckHolder {
            DeckHolder(outside: .init(
                world: { self.world },
                windows: { self.windows },
                iTerm2: { 42 },
                panes: panes,
                make: { window, pane in
                    let deck = StandIn(window, pane?.pane)
                    self.made.append(deck)
                    return deck
                }), hide: { self.hidden.append($0) })
        }
    }

    /// A session's deck with `agents` working cards.
    static func deck(_ session: String, _ focus: Focus = .unknown, lead: Focus? = nil, agents: Int) -> Deck {
        Deck(session: session, process: ProcessStamp(running: session), focus: focus, leadFocus: lead, cards: Cards(cards: (0..<agents).map { n in
            Card(key: "\(session)/\(n)", name: "agent \(n)", label: Label("opus", "high"), context: nil, state: .working,
                 transcript: [], family: nil)
        }))
    }

    @Test("A first agent shows a Deck over iTerm2's front window with its cards, and only new cards are offered again")
    func firstAgent() {
        let mac = Mac(), holder = mac.holder()
        holder.turn(.on)
        holder.take([Self.deck("a", agents: 0)])
        #expect(mac.made.isEmpty, "a session with no agents has no Deck")
        holder.take([Self.deck("a", agents: 3)])
        #expect(mac.made.map(\.window) == [Self.w1])
        holder.take([Self.deck("a", agents: 3)])
        holder.take([Self.deck("a", agents: 4)])
        #expect(mac.made[0].said == ["show", "offer 3", "offer 4"])
    }

    @Test("The last agent's end closes the Deck, a new first agent makes another, and the session's end closes that")
    func agentsEnd() {
        let mac = Mac(), holder = mac.holder()
        holder.turn(.on)
        holder.take([Self.deck("a", agents: 1)])
        holder.take([Self.deck("a", agents: 0)])
        #expect(holder.held.isEmpty)
        holder.take([Self.deck("a", agents: 2)])
        holder.take([])
        #expect(mac.made.map(\.said) == [["show", "offer 1", "close"], ["show", "offer 2", "close"]])
        #expect(holder.held.isEmpty)
    }

    @Test("The focus moves the window's one Deck from session to session, each with its own cards")
    func focusMoves() {
        let mac = Mac(), holder = mac.holder()
        holder.turn(.on)
        holder.take([Self.deck("a", .focused, agents: 2)])
        holder.take([Self.deck("a", .blurred, agents: 2), Self.deck("b", .focused, agents: 1)])
        #expect(holder.held[.window(Self.w1)]?.session == SessionID("b"))
        holder.take([Self.deck("a", .focused, agents: 2), Self.deck("b", .blurred, agents: 1)])
        #expect(holder.held[.window(Self.w1)]?.session == SessionID("a"))
        #expect(mac.made.count == 1)
        #expect(mac.made[0].said == ["show", "offer 2", "offer 1", "offer 2"])
    }

    @Test("The switch off closes every Deck, and on brings back those that should show, with the newest cards")
    func switchOffAndOn() {
        let mac = Mac(), holder = mac.holder()
        holder.turn(.on)
        mac.world = World(itermIsActive: true, front: Self.w1)
        holder.take([Self.deck("a", .focused, agents: 1)])
        mac.world = World(itermIsActive: true, front: Self.w2)
        holder.take([Self.deck("a", .focused, agents: 1), Self.deck("b", .focused, agents: 2)])
        #expect(mac.made.map(\.window) == [Self.w1, Self.w2])
        holder.turn(.off)
        #expect(holder.held.isEmpty)
        #expect(mac.made.map(\.said) == [["show", "offer 1", "close"], ["show", "offer 2", "close"]])
        holder.take([Self.deck("a", .focused, agents: 3), Self.deck("b", .focused, agents: 2)])
        #expect(mac.made.count == 2, "nothing is made while the switch is off")
        holder.turn(.on)
        #expect(mac.made.dropFirst(2).map(\.window) == [Self.w1, Self.w2])
        #expect(mac.made.dropFirst(2).map(\.said) == [["show", "offer 3"], ["show", "offer 2"]])
    }

    @Test("A session against the default closes its own Deck or shows it alone, and one that follows it again is as before")
    func oneSessionAgainst() {
        let mac = Mac(), holder = mac.holder()
        holder.turn(.on)
        holder.take([Self.deck("a", .focused, agents: 1)])
        mac.world = World(itermIsActive: true, front: Self.w2)
        holder.take([Self.deck("a", .focused, agents: 1), Self.deck("b", .focused, agents: 2)])
        holder.turn(.on(but: "a"))
        #expect(Set(holder.held.keys) == [.window(Self.w2)])
        #expect(mac.made.map(\.said) == [["show", "offer 1", "close"], ["show", "offer 2"]], "b's Deck was not touched")
        holder.take([Self.deck("a", .focused, agents: 3), Self.deck("b", .focused, agents: 2)])
        #expect(mac.made.count == 2, "a's new cards make no Deck")
        holder.turn(.on)
        #expect(mac.made.dropFirst(2).map(\.window) == [Self.w1])
        #expect(mac.made.dropFirst(2).map(\.said) == [["show", "offer 3"]])
        holder.turn(.off(but: "a"))
        #expect(Set(holder.held.keys) == [.window(Self.w1)], "with the default off, a's Deck is the only one")
    }

    @Test("A press of a Deck's hide button names the session whose cards it shows, and the Deck goes when the switch says so")
    func hidePress() {
        let mac = Mac(), holder = mac.holder()
        holder.turn(.on)
        holder.take([Self.deck("a", .focused, agents: 1)])
        mac.made[0].hidePressed?()
        #expect(mac.hidden == [ProcessStamp(running: "a")])
        #expect(Set(holder.held.keys) == [.window(Self.w1)], "the holder hides nothing by itself")
        // The focus moves the window's one Deck to b, and its button with it.
        holder.take([Self.deck("a", .blurred, agents: 1), Self.deck("b", .focused, agents: 2)])
        mac.made[0].hidePressed?()
        #expect(mac.hidden == [ProcessStamp(running: "a"), ProcessStamp(running: "b")])
        holder.turn(.on(but: "b"))
        #expect(holder.held.isEmpty)
        #expect(mac.made.map(\.said) == [["show", "offer 1", "offer 2", "close"]])
    }

    @Test("A session whose process has no known start has a Deck with no hide button")
    func noStampNoButton() {
        let mac = Mac(), holder = mac.holder()
        holder.turn(.on)
        let named = Self.deck("b", .focused, agents: 1)
        holder.take([Deck(session: "b", process: nil, focus: .focused, leadFocus: nil, cards: named.cards)])
        #expect(mac.made.count == 1)
        #expect(mac.made[0].hidePressed == nil)
        holder.take([named])
        #expect(mac.made[0].hidePressed != nil, "the hub read the start later")
    }

    /// Both sessions lie in w1, whose Deck is the one of the session that last had the focus there.
    @Test("A window's Deck does not fall back to another session when the one that last had the focus is turned off")
    func noFallBack() {
        let mac = Mac(), holder = mac.holder()
        holder.turn(.on)
        holder.take([Self.deck("a", .focused, agents: 1)])
        holder.take([Self.deck("a", .blurred, agents: 1), Self.deck("b", .focused, agents: 2)])
        holder.turn(.on(but: "b"))
        #expect(holder.held.isEmpty)
        holder.take([Self.deck("a", .focused, agents: 1), Self.deck("b", .blurred, agents: 2)])
        #expect(holder.held[.window(Self.w1)]?.session == SessionID("a"))
    }

    @Test("A closed window's Deck closes and the other stays; a minimized window keeps its Deck")
    func closedWindow() {
        let mac = Mac(), holder = mac.holder()
        holder.turn(.on)
        holder.take([Self.deck("a", .focused, agents: 1)])
        mac.world = World(itermIsActive: true, front: Self.w2)
        holder.take([Self.deck("a", .focused, agents: 1), Self.deck("b", .focused, agents: 1)])
        mac.made[0].windowGone?()
        #expect(Set(holder.held.keys) == [.window(Self.w1), .window(Self.w2)], "w1 is minimized: iTerm2 still has it")
        mac.windows = [Self.w2]
        mac.made[0].windowGone?()
        #expect(Set(holder.held.keys) == [.window(Self.w2)])
        #expect(mac.made.map(\.said) == [["show", "offer 1", "close"], ["show", "offer 1"]])
        holder.take([Self.deck("a", .focused, agents: 2), Self.deck("b", .focused, agents: 1)])
        #expect(mac.made.count == 2, "a's window is forgotten, so a's next cards make no Deck until it has the focus again")
    }

    @Test("The holder holds nothing while the switch is off, and nothing while no session is at work")
    func holdsNothing() {
        let mac = Mac(), holder = mac.holder()
        holder.take([Self.deck("a", .focused, agents: 2), Self.deck("b", agents: 1)])
        #expect(holder.held.isEmpty)
        #expect(mac.made.isEmpty)
        holder.turn(.on)
        #expect(Set(holder.held.keys) == [.window(Self.w1)])
        holder.take([Self.deck("a", .focused, agents: 0), Self.deck("b", agents: 0)])
        #expect(holder.held.isEmpty)
        #expect(mac.made.map(\.said) == [["show", "offer 2", "close"]], "b says unknown, so it does not take w1 from a, which says its focus")
    }

    @Test("Started on the hub's stream and the switch's, the holder shows a Deck, and its stop closes it")
    func startAndStop() async {
        let mac = Mac(), holder = mac.holder()
        let (decks, told) = AsyncStream.makeStream(of: [Deck].self, bufferingPolicy: .bufferingNewest(1))
        let (choices, turned) = AsyncStream.makeStream(of: DeckChoices.self, bufferingPolicy: .bufferingNewest(1))
        holder.start(decks: decks, choices: choices)
        turned.yield(.on)
        told.yield([Self.deck("a", agents: 2)])
        for _ in 0..<1000 where mac.made.isEmpty { await Task.yield() }
        #expect(mac.made.map(\.said) == [["show", "offer 2"]])
        holder.stop()
        #expect(mac.made.map(\.said) == [["show", "offer 2", "close"]])
        #expect(holder.held.isEmpty)
    }
}
