import Foundation
import ITerm2
@testable import DeckWindow
import Testing

/// Which Decks show once panes are known. A pane is a handle the test makes, as the reader of panes would give one.
/// Each expected value is worked out by hand from the script: who has the focus, whose pane was read, who has agents.
@Suite("Which Decks show on panes")
struct PaneBindingTests {
    static let a = SessionID("a"), b = SessionID("b"), u = SessionID("u")
    static let w1 = WindowNumber(101), w2 = WindowNumber(102)
    static let p1 = PaneHandle("p1" as NSString), p2 = PaneHandle("p2" as NSString)
    static let here = World(itermIsActive: true, front: w1)

    static func on(_ window: WindowNumber, _ session: SessionID) -> Shown {
        Shown(window: window, session: session)
    }

    struct Run {
        var binding = DeckBinding()
        mutating func play(_ events: SessionEvent..., in world: World = PaneBindingTests.here) -> [DeckSpot: Shown] {
            for event in events { binding.apply(event, in: world) }
            return binding.shown
        }
    }

    @Test("A focus binds a pane: the session's Deck lies on that pane while it has agents")
    func focusBindsAPane() {
        var run = Run()
        #expect(run.play(.focus(Self.a, .focused), .leadFocus(Self.a, .focused), .pane(Self.a, Self.p1)) == [:])
        #expect(run.play(.firstAgent(Self.a)) == [.pane(Self.p1): Self.on(Self.w1, Self.a)])
        #expect(run.play(.noAgents(Self.a)) == [:])
        #expect(run.play(.firstAgent(Self.a)) == [.pane(Self.p1): Self.on(Self.w1, Self.a)], "the pane stays the session's")
    }

    @Test("A focus that moves to a plain shell or to another session's pane hides nothing, and two sessions in two panes each have a Deck")
    func focusElsewhereHidesNothing() {
        var run = Run()
        _ = run.play(.focus(Self.a, .focused), .leadFocus(Self.a, .focused), .pane(Self.a, Self.p1), .firstAgent(Self.a))
        // A plain shell takes the focus: only a's blur is posted.
        #expect(run.play(.focus(Self.a, .blurred), .leadFocus(Self.a, .blurred)) == [.pane(Self.p1): Self.on(Self.w1, Self.a)])
        // Another session's pane takes it, and that session has no agents yet.
        #expect(run.play(.focus(Self.b, .focused), .leadFocus(Self.b, .focused), .pane(Self.b, Self.p2))
            == [.pane(Self.p1): Self.on(Self.w1, Self.a)])
        #expect(run.play(.firstAgent(Self.b)) == [.pane(Self.p1): Self.on(Self.w1, Self.a), .pane(Self.p2): Self.on(Self.w1, Self.b)])
        // a gets the focus back: nothing moves.
        #expect(run.play(.focus(Self.b, .blurred), .leadFocus(Self.b, .blurred), .focus(Self.a, .focused), .leadFocus(Self.a, .focused),
                         .pane(Self.a, Self.p1))
            == [.pane(Self.p1): Self.on(Self.w1, Self.a), .pane(Self.p2): Self.on(Self.w1, Self.b)])
    }

    @Test("A teammate's pane with the focus is its lead's room's focus, and never the lead's pane")
    func teammateKeepsTheLeadsPane() {
        var run = Run()
        _ = run.play(.focus(Self.a, .focused), .leadFocus(Self.a, .focused), .pane(Self.a, Self.p1), .firstAgent(Self.a))
        // The person clicks into the teammate's pane, p2. The lead posts its blur first, then the teammate its focus,
        // so the room's focus goes out and comes back while the lead's stays out. A read then finds p2.
        #expect(run.play(.focus(Self.a, .blurred), .leadFocus(Self.a, .blurred), .focus(Self.a, .focused), .pane(Self.a, Self.p2))
            == [.pane(Self.p1): Self.on(Self.w1, Self.a)])
        // Back in the lead's pane, the read finds p1.
        #expect(run.play(.leadFocus(Self.a, .focused), .pane(Self.a, Self.p1)) == [.pane(Self.p1): Self.on(Self.w1, Self.a)])
    }

    @Test("A pane read after the session's focus moved on is not the session's, and it keeps the window's rule")
    func lateReadIsDropped() {
        var run = Run()
        // The focus moves on before the read lands: what was read is another pane, and it is not taken.
        #expect(run.play(.focus(Self.a, .focused), .leadFocus(Self.a, .focused), .firstAgent(Self.a), .focus(Self.a, .blurred), .leadFocus(Self.a, .blurred), .pane(Self.a, Self.p2))
            == [.window(Self.w1): Self.on(Self.w1, Self.a)])
        // A read for a session that is bound nowhere is not taken either.
        #expect(run.play(.pane(Self.b, Self.p2)) == [.window(Self.w1): Self.on(Self.w1, Self.a)])
    }

    @Test("A late read that names another session's pane is dropped when the session holds a pane of its own")
    func lateReadKeepsThePanes() {
        var run = Run()
        _ = run.play(.focus(Self.a, .focused), .leadFocus(Self.a, .focused), .pane(Self.a, Self.p1), .firstAgent(Self.a))
        _ = run.play(.focus(Self.a, .blurred), .leadFocus(Self.a, .blurred), .focus(Self.b, .focused), .leadFocus(Self.b, .focused),
                     .pane(Self.b, Self.p2), .firstAgent(Self.b))
        // The person goes from b's pane to a's and on to b's faster than a's blur is posted: a's read finds p2.
        #expect(run.play(.focus(Self.a, .focused), .leadFocus(Self.a, .focused), .pane(Self.a, Self.p2))
            == [.pane(Self.p1): Self.on(Self.w1, Self.a), .pane(Self.p2): Self.on(Self.w1, Self.b)])
    }

    @Test("A pane is one session's: the newest claim takes it, and the other session keeps the window's rule")
    func newestClaimTakesThePane() {
        var run = Run()
        _ = run.play(.focus(Self.a, .focused), .leadFocus(Self.a, .focused), .pane(Self.a, Self.p1), .firstAgent(Self.a))
        // b's read found the same pane: a's read was the wrong one, and a has no pane now. b was the last to have the
        // focus, and it has a pane, so the window has no Deck of its own.
        #expect(run.play(.focus(Self.a, .blurred), .leadFocus(Self.a, .blurred), .focus(Self.b, .focused), .leadFocus(Self.b, .focused), .pane(Self.b, Self.p1), .firstAgent(Self.b))
            == [.pane(Self.p1): Self.on(Self.w1, Self.b)])
        // a gets the focus back and its own pane is read.
        #expect(run.play(.focus(Self.b, .blurred), .leadFocus(Self.b, .blurred), .focus(Self.a, .focused), .leadFocus(Self.a, .focused), .pane(Self.a, Self.p2))
            == [.pane(Self.p1): Self.on(Self.w1, Self.b), .pane(Self.p2): Self.on(Self.w1, Self.a)])
    }

    @Test("A session whose pane is never known keeps the window's rule beside the Decks on panes")
    func neverKnown() {
        var run = Run()
        // a says its focus, and the app may not read panes: no pane comes.
        #expect(run.play(.focus(Self.a, .focused), .leadFocus(Self.a, .focused), .firstAgent(Self.a)) == [.window(Self.w1): Self.on(Self.w1, Self.a)])
        // u says unknown and binds at its first agent in w2, where no session says its focus.
        #expect(run.play(.focus(Self.u, .unknown), .leadFocus(Self.u, .unknown), .firstAgent(Self.u), in: World(itermIsActive: true, front: Self.w2))
            == [.window(Self.w1): Self.on(Self.w1, Self.a), .window(Self.w2): Self.on(Self.w2, Self.u)])
        // b's pane is known in w1: its Deck is on its pane, and w1's own Deck goes, because b had the focus last.
        #expect(run.play(.focus(Self.a, .blurred), .leadFocus(Self.a, .blurred), .focus(Self.b, .focused), .leadFocus(Self.b, .focused), .pane(Self.b, Self.p1), .firstAgent(Self.b))
            == [.pane(Self.p1): Self.on(Self.w1, Self.b), .window(Self.w2): Self.on(Self.w2, Self.u)])
    }

    @Test("A session that gets the focus in another window takes its Deck there, and one that ends or loses its window loses its pane")
    func movesAndEnds() {
        var run = Run()
        let second = World(itermIsActive: true, front: Self.w2)
        _ = run.play(.focus(Self.a, .focused), .leadFocus(Self.a, .focused), .pane(Self.a, Self.p1), .firstAgent(Self.a))
        // Its tab went to w2: until a new read, its Deck is on the pane it had, in w2.
        #expect(run.play(.focus(Self.a, .focused), .leadFocus(Self.a, .focused), in: second) == [.pane(Self.p1): Self.on(Self.w2, Self.a)])
        run.binding.keep(windows: [Self.w1])
        #expect(run.binding.shown == [:], "w2 closed")
        // a binds again by the focus, and no pane is read for it: its old pane is forgotten.
        #expect(run.play(.focus(Self.a, .focused), .leadFocus(Self.a, .focused)) == [.window(Self.w1): Self.on(Self.w1, Self.a)])
        _ = run.play(.pane(Self.a, Self.p1))
        #expect(run.play(.ended(Self.a), .focus(Self.a, .focused), .leadFocus(Self.a, .focused), .firstAgent(Self.a)) == [.window(Self.w1): Self.on(Self.w1, Self.a)],
                "an ended session's pane goes with it")
    }

    @Test("A session that says nothing of its focus takes a guessed pane at its first agent, until its agents end")
    func guessedPane() {
        var run = Run()
        #expect(run.play(.firstAgent(Self.u), .guessedPane(Self.u, Self.p1)) == [.pane(Self.p1): Self.on(Self.w1, Self.u)])
        // The agents end, and the guess goes with them: the next first agent is over the window until a guess comes again.
        #expect(run.play(.noAgents(Self.u), .firstAgent(Self.u)) == [.window(Self.w1): Self.on(Self.w1, Self.u)])
        #expect(run.play(.guessedPane(Self.u, Self.p1)) == [.pane(Self.p1): Self.on(Self.w1, Self.u)])
        // The lead's pane gets the focus, and the pane read then is the session's, now for good.
        #expect(run.play(.leadFocus(Self.u, .focused), .pane(Self.u, Self.p2), .noAgents(Self.u), .firstAgent(Self.u))
            == [.pane(Self.p2): Self.on(Self.w1, Self.u)])
    }

    @Test("A guess does not count once the lead has said its focus, nor for a session with no agents, nor for another session's pane")
    func guessRefused() {
        var said = Run()
        #expect(said.play(.leadFocus(Self.a, .blurred), .firstAgent(Self.a), .guessedPane(Self.a, Self.p1)) == [.window(Self.w1): Self.on(Self.w1, Self.a)])
        var idle = Run()
        #expect(idle.play(.guessedPane(Self.u, Self.p1), .firstAgent(Self.u)) == [.window(Self.w1): Self.on(Self.w1, Self.u)])
        // b holds p1 in w1. u starts its first agent in w2, and the focused pane read is still b's p1.
        var held = Run()
        _ = held.play(.focus(Self.b, .focused), .leadFocus(Self.b, .focused), .pane(Self.b, Self.p1), .firstAgent(Self.b))
        let w2 = World(itermIsActive: true, front: Self.w2)
        #expect(held.play(.firstAgent(Self.u), .guessedPane(Self.u, Self.p1), in: w2)
            == [.pane(Self.p1): Self.on(Self.w1, Self.b), .window(Self.w2): Self.on(Self.w2, Self.u)])
    }
}
