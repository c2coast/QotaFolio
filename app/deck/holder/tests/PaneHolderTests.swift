import DeckWindow
import Foundation
import ITerm2
import Kit
@testable import QotaFolioKit
import Testing

/// iTerm2's focused pane as a test sets it: a pane, or gone when the focus is in no pane. The next `silent` reads of
/// it get no answer. It counts each read of it. A pane's read gives the lines the test set for it, or gone: the
/// holder reads lines only to guess a pane, because its Decks are stand-ins and a Deck reads its own pane.
final class HandFocus: PaneSource, @unchecked Sendable {
    private let lock = NSLock()
    private var pane: PaneHandle?
    private var quiet = 0
    private var count = 0

    var silent: Int {
        get { lock.withLock { quiet } }
        set { lock.withLock { quiet = newValue } }
    }

    var focused: PaneHandle? {
        get { lock.withLock { pane } }
        set { lock.withLock { pane = newValue } }
    }

    var reads: Int { lock.withLock { count } }

    /// The lines of each pane that a read finds.
    var lines: [PaneHandle: [String]] {
        get { lock.withLock { text } }
        set { lock.withLock { text = newValue } }
    }

    private var text: [PaneHandle: [String]] = [:]

    func focusedPane(processID: pid_t) -> PaneAnswer<PaneHandle> {
        lock.withLock {
            count += 1
            if quiet > 0 {
                quiet -= 1
                return .unanswered
            }
            return pane.map { .found($0) } ?? .gone
        }
    }

    func read(_ pane: PaneHandle) -> PaneAnswer<Pane> {
        guard let lines = lines[pane] else { return .gone }
        return .found(Pane(bounds: .zero, firstCell: .zero, lines: lines))
    }
}

/// The holder with panes: the Mac and the stand-in Decks of `HolderTests`, and iTerm2's focused pane set by hand. A
/// session's first post says its focus with no agents, as a session's start does. Each expected list is worked out by
/// hand from the posts: whose pane has the focus at each, and who has agents.
@Suite("The holder of the Decks on panes")
@MainActor
struct PaneHolderTests {
    typealias T = HolderTests
    static let p1 = PaneHandle("p1" as NSString), p2 = PaneHandle("p2" as NSString)

    /// Takes a value and waits for the reads of the focused pane that it started.
    static func take(_ holder: DeckHolder, _ decks: [Deck]) async {
        holder.take(decks)
        await holder.focusRead?.value
    }

    /// Takes the switch's new value and waits for the reads of the focused pane that it started.
    static func turn(_ holder: DeckHolder, _ choices: DeckChoices) async {
        holder.turn(choices)
        await holder.focusRead?.value
    }

    /// The person types `/deck` where he has been all along: the last focus event came while a's Deck was off, so
    /// nothing after it says to read the pane.
    @Test("/deck typed in a pane whose focus never moved puts the Deck on that pane, not over the window")
    func turnedOnInItsPane() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.off)
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .focused, agents: 0)])
        await Self.take(holder, [T.deck("a", .focused, agents: 2)])
        #expect(holder.held.isEmpty)
        #expect(mac.panes.reads == 0)
        await Self.turn(holder, .off(but: "a"))
        #expect(Set(holder.held.keys) == [.pane(Self.p1)])
        #expect(mac.panes.reads == 1)
        // Off and on again: the same pane.
        await Self.turn(holder, .off)
        #expect(holder.held.isEmpty)
        await Self.turn(holder, .off(but: "a"))
        #expect(Set(holder.held.keys) == [.pane(Self.p1)])
    }

    @Test("/deck typed before the first agent reads the pane too, and the first agent's Deck lies on it")
    func turnedOnBeforeItsAgents() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.off)
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .focused, agents: 0)])
        await Self.turn(holder, .off(but: "a"))
        #expect(holder.held.isEmpty)
        await Self.take(holder, [T.deck("a", .focused, agents: 2)])
        #expect(mac.made.map(\.pane) == [Self.p1])
    }

    @Test("A Deck turned on for a session that says nothing of its focus takes the focused pane when it shows agent rows")
    func turnedOnWithNoFocusSaid() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.off)
        mac.panes.focused = Self.p1
        mac.panes.lines = [Self.p1: Self.rows]
        await Self.take(holder, [T.deck("a", agents: 2)])
        #expect(mac.panes.reads == 0)
        await Self.turn(holder, .off(but: "a"))
        #expect(Set(holder.held.keys) == [.pane(Self.p1)])
    }

    @Test("Only the session whose Deck may show again is read for: not one whose Deck is off, nor one that showed all along")
    func readsForThatSessionAlone() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.on(but: "a", "b"))
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .focused, agents: 1), T.deck("b", .blurred, agents: 1)])
        #expect(mac.panes.reads == 0, "a's focus while its Deck is off")
        await Self.turn(holder, .on(but: "a"))
        #expect(mac.panes.reads == 0, "b says that its pane has not the focus")
        await Self.turn(holder, .on)
        #expect(mac.panes.reads == 1)
        await Self.turn(holder, .on(but: "b"))
        #expect(mac.panes.reads == 1, "a's Deck showed already")
    }

    @Test("A focus binds the focused pane: the first agent makes a Deck on it, and more agents ask it to read its pane")
    func focusBindsAPane() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.on)
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .focused, agents: 0)])
        holder.take([T.deck("a", .focused, agents: 2)])
        #expect(Set(holder.held.keys) == [.pane(Self.p1)])
        #expect(mac.made.map(\.window) == [T.w1])
        #expect(mac.made.map(\.pane) == [Self.p1])
        holder.take([T.deck("a", .focused, agents: 3)])
        #expect(mac.made[0].said == ["show", "offer 2", "offer 3", "read"])
    }

    @Test("A focus read that gets no answer keeps the session's pane and is asked again, up to three times")
    func silentFocusKeepsThePane() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.on)
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .focused, agents: 0)])
        holder.take([T.deck("a", .focused, agents: 2)])
        #expect(Set(holder.held.keys) == [.pane(Self.p1)])
        #expect(mac.panes.reads == 1)
        // The focus moves to the other pane, and iTerm2 does not answer three times: a keeps p1, and asked three times.
        mac.panes.focused = Self.p2
        mac.panes.silent = 3
        await Self.take(holder, [T.deck("a", .blurred, agents: 2)])
        await Self.take(holder, [T.deck("a", .focused, agents: 2)])
        #expect(Set(holder.held.keys) == [.pane(Self.p1)])
        #expect(mac.panes.reads == 4)
        // The next post that says the focus moved is answered, and a takes p2.
        await Self.take(holder, [T.deck("a", .blurred, agents: 2)])
        await Self.take(holder, [T.deck("a", .focused, agents: 2)])
        #expect(Set(holder.held.keys) == [.pane(Self.p2)])
        #expect(mac.panes.reads == 5)
    }

    @Test("A focus read that gets no answer once is asked again, and the second finds the pane")
    func silentFocusAsksAgain() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.on)
        mac.panes.focused = Self.p1
        mac.panes.silent = 1
        await Self.take(holder, [T.deck("a", .focused, agents: 0)])
        holder.take([T.deck("a", .focused, agents: 2)])
        #expect(Set(holder.held.keys) == [.pane(Self.p1)])
        #expect(mac.panes.reads == 2)
    }

    @Test("A change of tab posts a blur, which asks the Deck to read its pane, and the Deck stays held for the return")
    func tabLeavesAndReturns() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.on)
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .focused, agents: 0)])
        holder.take([T.deck("a", .focused, agents: 2)])
        mac.panes.focused = nil
        await Self.take(holder, [T.deck("a", .blurred, agents: 2)])
        #expect(Set(holder.held.keys) == [.pane(Self.p1)])
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .focused, agents: 2)])
        #expect(mac.made.count == 1)
        #expect(mac.made[0].said == ["show", "offer 2", "read", "read"])
    }

    @Test("Two sessions in two panes of one window each have a Deck, and another session's pane taking the focus hides neither")
    func twoPanes() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.on)
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .focused, agents: 0)])
        holder.take([T.deck("a", .focused, agents: 2)])
        // A second session in a split takes the focus; it starts, then has an agent.
        mac.panes.focused = Self.p2
        await Self.take(holder, [T.deck("a", .blurred, agents: 2), T.deck("b", .focused, agents: 0)])
        holder.take([T.deck("a", .blurred, agents: 2), T.deck("b", .focused, agents: 1)])
        #expect(Set(holder.held.keys) == [.pane(Self.p1), .pane(Self.p2)])
        #expect(mac.made.map(\.window) == [T.w1, T.w1])
        #expect(mac.made.map(\.said) == [["show", "offer 2", "read"], ["show", "offer 1"]])
        // A plain shell takes the focus: b blurs, and both Decks stay.
        await Self.take(holder, [T.deck("a", .blurred, agents: 2), T.deck("b", .blurred, agents: 1)])
        #expect(Set(holder.held.keys) == [.pane(Self.p1), .pane(Self.p2)])
        #expect(mac.made.allSatisfy { !$0.said.contains("close") })
    }

    @Test("A teammate's pane taking the focus reads no pane, and the lead's Deck stays on the lead's pane")
    func teammateTakesTheFocus() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.on)
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .focused, agents: 0)])
        holder.take([T.deck("a", .focused, agents: 2)])
        #expect(mac.panes.reads == 1)
        // The person clicks into the teammate's pane, p2. The lead's blur comes first, then the teammate's focus,
        // which the lead's room says as its own.
        mac.panes.focused = Self.p2
        await Self.take(holder, [T.deck("a", .blurred, agents: 2)])
        await Self.take(holder, [T.deck("a", .focused, lead: .blurred, agents: 2)])
        #expect(Set(holder.held.keys) == [.pane(Self.p1)])
        #expect(mac.panes.reads == 1, "the focused pane is the teammate's, and is not read")
        // Back in the lead's pane: the teammate's blur, then the lead's focus, at which p1 is read again.
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .blurred, agents: 2)])
        await Self.take(holder, [T.deck("a", .focused, agents: 2)])
        #expect(mac.panes.reads == 2)
        #expect(Set(holder.held.keys) == [.pane(Self.p1)])
        #expect(mac.made.count == 1)
    }

    @Test("A session whose pane is never read keeps its Deck over the window, and its end closes the Deck on a pane")
    func neverKnownAndEnded() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.on)
        await Self.take(holder, [T.deck("a", .focused, agents: 0)])
        holder.take([T.deck("a", .focused, agents: 2)])
        #expect(Set(holder.held.keys) == [.window(T.w1)])
        #expect(mac.made.map(\.pane) == [nil])
        #expect(mac.panes.reads == 1, "one read of the focused pane, at the post that said a's pane has the focus")
        mac.panes.focused = Self.p2
        mac.world = World(itermIsActive: true, front: T.w2)
        await Self.take(holder, [T.deck("a", .focused, agents: 2), T.deck("b", .focused, agents: 0)])
        holder.take([T.deck("a", .focused, agents: 2), T.deck("b", .focused, agents: 1)])
        #expect(Set(holder.held.keys) == [.window(T.w1), .pane(Self.p2)])
        holder.take([T.deck("a", .focused, agents: 2)])
        #expect(Set(holder.held.keys) == [.window(T.w1)])
        #expect(mac.made.map(\.said) == [["show", "offer 2"], ["show", "offer 1", "close"]])
    }

    @Test("No pane is read while the switch is off, or at a focus or the switch's change while iTerm2 is not the active app")
    func readsNothing() async {
        let mac = T.Mac(), holder = mac.holder()
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .focused, agents: 0)])
        #expect(mac.panes.reads == 0)
        mac.world = World(itermIsActive: false, front: T.w1)
        await Self.turn(holder, .on)
        await Self.take(holder, [T.deck("a", .blurred, agents: 0)])
        await Self.take(holder, [T.deck("a", .focused, agents: 0)])
        #expect(mac.panes.reads == 0)
    }

    /// The foot of a pane with one agent row under the prompt, and a plain shell's.
    static let rows = ["────────", "❯", "────────", "  ⏸ mode line", "", "  ⏺ main", "  ◯ general-purpose  8s"]
    static let shell = ["bash-3.2$"]

    @Test("A session that says nothing of its focus takes the focused pane at its first agent when the pane shows agent rows")
    func guessAtFirstAgent() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.on)
        mac.panes.focused = Self.p1
        mac.panes.lines = [Self.p1: Self.rows]
        await Self.take(holder, [T.deck("a", agents: 0)])
        #expect(mac.panes.reads == 0, "no read before the first agent")
        await Self.take(holder, [T.deck("a", agents: 2)])
        #expect(Set(holder.held.keys) == [.pane(Self.p1)])
        #expect(mac.made.map(\.pane) == [nil, Self.p1], "the Deck made over the window at the first agent moves to the pane")
        #expect(mac.panes.reads == 1)
    }

    @Test("A focused pane with no agent rows is read four times and not taken, and a focus in no pane is read once")
    func noGuess() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.on)
        mac.panes.focused = Self.p1
        mac.panes.lines = [Self.p1: Self.shell]
        await Self.take(holder, [T.deck("a", agents: 2)])
        #expect(Set(holder.held.keys) == [.window(T.w1)])
        #expect(mac.panes.reads == 4)
        mac.panes.focused = nil
        await Self.take(holder, [T.deck("a", agents: 0)])
        await Self.take(holder, [T.deck("a", agents: 1)])
        #expect(mac.panes.reads == 5)
    }

    @Test("A session that said its focus is not guessed for")
    func noGuessAfterFocus() async {
        let mac = T.Mac(), holder = mac.holder()
        holder.turn(.on)
        mac.panes.lines = [Self.p1: Self.rows]
        await Self.take(holder, [T.deck("a", .blurred, agents: 0)])
        mac.panes.focused = Self.p1
        await Self.take(holder, [T.deck("a", .blurred, agents: 2)])
        #expect(mac.panes.reads == 0)
    }
}
