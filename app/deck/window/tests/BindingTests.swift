import ITerm2
@testable import DeckWindow
import Testing

@Suite("Which session a window's Deck shows")
struct BindingTests {
    static let a = SessionID("a"), b = SessionID("b"), c = SessionID("c"), x = SessionID("x"), u = SessionID("u")
    static let w1 = WindowNumber(101), w2 = WindowNumber(102)

    static func world(front: WindowNumber?, active: Bool = true) -> World {
        World(itermIsActive: active, front: front)
    }

    /// Events from a script, each in the world it names.
    struct Run {
        var binding = DeckBinding()
        mutating func play(_ event: SessionEvent, _ world: World) -> [WindowNumber: SessionID] {
            binding.apply(event, in: world)
            return shown
        }

        /// Each window's Deck and the session it shows. These cases read no pane, so every Deck is over its window,
        /// and a Deck over a pane is an issue.
        var shown: [WindowNumber: SessionID] {
            var windows: [WindowNumber: SessionID] = [:]
            for (spot, deck) in binding.shown {
                guard case let .window(window) = spot, window == deck.window else {
                    Issue.record("a Deck that is not over its window: \(spot)")
                    continue
                }
                windows[window] = deck.session
            }
            return windows
        }
    }

    @Test("Three sessions in one window: one Deck, for the session that last had the focus, while it has agents")
    func threeSessionsOneWindow() {
        var run = Run()
        let here = Self.world(front: Self.w1)
        #expect(run.play(.focus(Self.a, .focused), here) == [:])
        #expect(run.play(.firstAgent(Self.a), here) == [Self.w1: Self.a])
        // The focus moves to b, which has no agents: the Deck hides.
        #expect(run.play(.focus(Self.a, .blurred), here) == [Self.w1: Self.a])
        #expect(run.play(.focus(Self.b, .focused), here) == [:])
        // b has its first agent: its Deck shows, and a's agents go on working unseen.
        #expect(run.play(.firstAgent(Self.b), here) == [Self.w1: Self.b])
        #expect(run.play(.focus(Self.b, .blurred), here) == [Self.w1: Self.b])
        // c has no agents and gets the focus: hide. a gets it back: a's Deck.
        #expect(run.play(.focus(Self.c, .focused), here) == [:])
        #expect(run.play(.focus(Self.c, .blurred), here) == [:])
        #expect(run.play(.focus(Self.a, .focused), here) == [Self.w1: Self.a])
    }

    @Test("When iTerm2 stops being the active app, every pane says blurred, and the window keeps its session and its Deck")
    func itermLeavesTheFront() {
        var run = Run()
        let here = Self.world(front: Self.w1)
        _ = run.play(.focus(Self.a, .focused), here)
        _ = run.play(.firstAgent(Self.a), here)
        let away = Self.world(front: Self.w1, active: false)
        #expect(run.play(.focus(Self.a, .blurred), away) == [Self.w1: Self.a])
        #expect(run.play(.focus(Self.b, .blurred), away) == [Self.w1: Self.a])
        // When he comes back to b's pane, b has the focus.
        #expect(run.play(.focus(Self.b, .focused), here) == [:])
    }

    @Test("A session that has no agents left hides its Deck, and shows it again with its next agent")
    func noAgentsLeft() {
        var run = Run()
        let here = Self.world(front: Self.w1)
        _ = run.play(.focus(Self.a, .focused), here)
        _ = run.play(.firstAgent(Self.a), here)
        #expect(run.play(.noAgents(Self.a), here) == [:])
        #expect(run.play(.firstAgent(Self.a), here) == [Self.w1: Self.a])
    }

    @Test("A session that ends leaves the window, and the session that had the focus before it is the last again")
    func ended() {
        var run = Run()
        let here = Self.world(front: Self.w1)
        for session in [Self.a, Self.b] {
            _ = run.play(.focus(session, .focused), here)
            _ = run.play(.firstAgent(session), here)
        }
        #expect(run.shown == [Self.w1: Self.b])
        #expect(run.play(.ended(Self.b), here) == [Self.w1: Self.a])
        #expect(run.play(.ended(Self.a), here) == [:])
        // A session that was never bound ends with no effect.
        #expect(run.play(.ended(Self.c), here) == [:])
    }

    @Test("Two windows each have their own Deck, and a session that gets the focus in the other window moves to it")
    func twoWindows() {
        var run = Run()
        let first = Self.world(front: Self.w1), second = Self.world(front: Self.w2)
        _ = run.play(.focus(Self.a, .focused), first)
        _ = run.play(.firstAgent(Self.a), first)
        _ = run.play(.focus(Self.x, .focused), second)
        #expect(run.play(.firstAgent(Self.x), second) == [Self.w1: Self.a, Self.w2: Self.x])
        // The tab of a goes to the second window and gets the focus there.
        #expect(run.play(.focus(Self.a, .focused), second) == [Self.w2: Self.a])
        // x had the focus there before; a is the last now. a moves back.
        #expect(run.play(.focus(Self.a, .focused), first) == [Self.w1: Self.a, Self.w2: Self.x])
    }

    @Test("A session binds only when it gets the focus while iTerm2 is the active app and has a front window")
    func bindsOnFocusOnly() {
        var run = Run()
        _ = run.play(.firstAgent(Self.a), Self.world(front: Self.w1))
        // a said nothing, so it counts as unknown and bound at its first agent.
        #expect(run.shown == [Self.w1: Self.a])
        var other = Run()
        _ = other.play(.focus(Self.b, .blurred), Self.world(front: Self.w1))
        #expect(other.play(.firstAgent(Self.b), Self.world(front: Self.w1)) == [:])
        #expect(other.play(.focus(Self.b, .focused), Self.world(front: Self.w1, active: false)) == [:])
        #expect(other.play(.focus(Self.b, .focused), Self.world(front: nil)) == [:])
        #expect(other.play(.focus(Self.b, .focused), Self.world(front: Self.w2)) == [Self.w2: Self.b])
    }

    @Test("A session that says unknown binds at its first agent, to iTerm2's front window then")
    func unknownBindsAtFirstAgent() {
        var run = Run()
        #expect(run.play(.focus(Self.u, .unknown), Self.world(front: Self.w1)) == [:])
        #expect(run.play(.firstAgent(Self.u), Self.world(front: Self.w2)) == [Self.w2: Self.u])
        // Its agents leave, and it starts again with iTerm2 in another app's shadow and its front window the first.
        #expect(run.play(.noAgents(Self.u), Self.world(front: Self.w2)) == [:])
        #expect(run.play(.firstAgent(Self.u), Self.world(front: Self.w1, active: false)) == [Self.w1: Self.u])
    }

    /// A session with no terminal, such as `claude -p`, says unknown on every build.
    @Test("A session that says unknown never takes the Deck of a window where a session says its focus")
    func unknownYieldsToKnown() {
        var run = Run()
        let here = Self.world(front: Self.w1)
        _ = run.play(.focus(Self.a, .focused), here)
        _ = run.play(.firstAgent(Self.a), here)
        _ = run.play(.focus(Self.u, .unknown), here)
        #expect(run.play(.firstAgent(Self.u), here) == [Self.w1: Self.a])
        #expect(run.play(.noAgents(Self.u), here) == [Self.w1: Self.a], "its agents' end leaves the window as it was")
    }

    /// On a build that cannot tell, every session says unknown, and the newest to start takes the window's Deck.
    @Test("Among sessions that all say unknown, the one whose first agent came last takes the window's Deck")
    func unknownIsNewestAmongUnknown() {
        var run = Run()
        let here = Self.world(front: Self.w1)
        _ = run.play(.firstAgent(Self.u), here)
        #expect(run.play(.firstAgent(Self.b), here) == [Self.w1: Self.b])
    }

    @Test("A session that is bound by the focus is not moved by its first agent")
    func focusedSessionStays() {
        var run = Run()
        _ = run.play(.focus(Self.a, .focused), Self.world(front: Self.w1))
        #expect(run.play(.firstAgent(Self.a), Self.world(front: Self.w2)) == [Self.w1: Self.a])
    }

    @Test("A closed window is forgotten: its Deck goes, the other window's stays, and its session binds again by the focus")
    func closedWindow() {
        var run = Run()
        _ = run.play(.focus(Self.a, .focused), Self.world(front: Self.w1))
        _ = run.play(.firstAgent(Self.a), Self.world(front: Self.w1))
        _ = run.play(.focus(Self.b, .focused), Self.world(front: Self.w2))
        #expect(run.play(.firstAgent(Self.b), Self.world(front: Self.w2)) == [Self.w1: Self.a, Self.w2: Self.b])
        run.binding.keep(windows: [Self.w2])
        #expect(run.shown == [Self.w2: Self.b], "w1 is closed; a minimized window would still be in the set")
        run.binding.keep(windows: [Self.w1, Self.w2])
        #expect(run.shown == [Self.w2: Self.b], "a window that comes back does not bring its sessions with it")
        #expect(run.play(.focus(Self.a, .focused), Self.world(front: Self.w1)) == [Self.w1: Self.a, Self.w2: Self.b])
        run.binding.keep(windows: [])
        #expect(run.shown == [:], "iTerm2 quit")
    }
}
