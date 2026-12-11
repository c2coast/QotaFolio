import ITerm2
import Kit

/// A Claude Code session, known by the identity the Room gives it: `Deck.session`.
public nonisolated struct SessionID: Hashable, Sendable, Comparable {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public static func < (lhs: SessionID, rhs: SessionID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// What an event is read against: whether iTerm2 is the active app, and iTerm2's front window, which the window list
/// says. It is the world at the moment of the event.
public nonisolated struct World: Equatable, Sendable {
    public let itermIsActive: Bool
    public let front: WindowNumber?

    public init(itermIsActive: Bool, front: WindowNumber?) {
        self.itermIsActive = itermIsActive
        self.front = front
    }
}

public nonisolated enum SessionEvent: Equatable, Sendable {
    /// A session's room gets or loses the focus: the lead's pane or a teammate's, or its build cannot tell.
    case focus(SessionID, Focus)
    /// The lead's own pane gets or loses the focus, or its build cannot tell.
    case leadFocus(SessionID, Focus)
    /// A session has its first agent, after having none.
    case firstAgent(SessionID)
    /// A session has no agents left.
    case noAgents(SessionID)
    /// A session ends.
    case ended(SessionID)
    /// iTerm2's focused pane, read after the session said that its lead's pane has the focus.
    case pane(SessionID, PaneHandle)
    /// iTerm2's focused pane, read at a session's first agent while its lead has said nothing of its focus, whose
    /// lines hold agent rows.
    case guessedPane(SessionID, PaneHandle)
}

/// Where a Deck lies: on a session's pane, or, for a session whose pane the app does not know, on its window.
public nonisolated enum DeckSpot: Hashable, Sendable {
    case window(WindowNumber)
    case pane(PaneHandle)
}

/// One Deck that shows: the iTerm2 window it lies in, and the session whose cards it shows.
public nonisolated struct Shown: Hashable, Sendable, Comparable {
    public let window: WindowNumber
    public let session: SessionID

    public init(window: WindowNumber, session: SessionID) {
        self.window = window
        self.session = session
    }

    public static func < (lhs: Shown, rhs: Shown) -> Bool {
        (lhs.window, lhs.session) < (rhs.window, rhs.session)
    }
}

/// Which Decks show, where each lies, and whose cards it shows.
///
/// - A session binds to iTerm2's front window when it gets the focus while iTerm2 is the active app. A session that
///   says `unknown`, or has said nothing, binds at its first agent instead, to iTerm2's front window then, unless a
///   session that says its focus is bound there: a build that cannot tell, or a session with no terminal, never takes
///   the Deck from a session that can. A session that is bound to a window and gets the focus in another is bound to
///   the other.
/// - A session's pane is its lead's: iTerm2's focused pane, read after the session said that its lead's own pane has
///   the focus. A teammate's pane with the focus is the room's focus and never the session's pane. The read counts
///   only while the session still says so, and a pane is one session's: the newest session to claim it has it, unless
///   that session holds a pane already and the other's pane was read and not guessed. A Claude Code process never
///   leaves its pane, so such a read was answered after the focus had moved on, and it is dropped. A session keeps its
///   pane until it ends, its window closes, or another pane is read for it.
/// - A session whose lead has said nothing of its focus at its first agent may take a guessed pane: iTerm2's focused
///   pane, when its lines hold agent rows. Claude Code hears a pane's focus only when it changes, so a session started
///   in a pane and never left says nothing, and its pane is the focused one. A guess never takes a pane that another
///   session holds, counts only while the lead still says nothing and the session has agents and no pane, and is
///   forgotten when the session's agents end, so a wrong guess lasts one run of agents at most. A pane read after a
///   focus replaces it.
/// - A session whose pane is known has a Deck on that pane while it has agents. The focus elsewhere hides nothing:
///   two sessions at work in two panes of one window each have a Deck. Whether the pane is on screen is the Deck's
///   to read.
/// - For the sessions whose pane is not known, a window's Deck shows the session that last had the focus in it, while
///   that session has agents and no pane. When the focus moves to a session of the window that has no agents, the
///   window's Deck hides, and it shows again when that session has agents or an earlier one gets the focus back.
/// - When iTerm2 stops being the active app, every pane says blurred. A blur changes nothing: the window keeps its
///   sessions and its Decks.
/// - A session that ends leaves its window's order, so the session that had the focus before it is the last again.
///   This is a reading of "last had the focus": it shows that session's Deck when it has agents, even if the post that
///   says its pane has the focus has not come yet.
public nonisolated struct DeckBinding: Equatable, Sendable {
    private var focus: [SessionID: Focus] = [:]
    private var leadFocus: [SessionID: Focus] = [:]
    private var working: Set<SessionID> = []
    /// For each window the sessions bound to it, from the one that had the focus longest ago to the one that last had it.
    private var order: [WindowNumber: [SessionID]] = [:]
    /// The pane of each session whose pane is known. No pane is two sessions'.
    private var panes: [SessionID: PaneHandle] = [:]
    /// The sessions whose pane is a guess.
    private var guessed: Set<SessionID> = []

    public init() {}

    public mutating func apply(_ event: SessionEvent, in world: World) {
        switch event {
        case let .focus(session, state):
            focus[session] = state
            if state == .focused, world.itermIsActive, let window = world.front { bind(session, to: window) }
        case let .leadFocus(session, state):
            leadFocus[session] = state
        case let .firstAgent(session):
            working.insert(session)
            if focus[session, default: .unknown] == .unknown, let window = world.front,
               order[window, default: []].allSatisfy({ focus[$0, default: .unknown] == .unknown }) {
                bind(session, to: window)
            }
        case let .noAgents(session):
            working.remove(session)
            if guessed.remove(session) != nil { panes[session] = nil }
        case let .ended(session):
            working.remove(session)
            focus[session] = nil
            leadFocus[session] = nil
            unbind(session)
        case let .pane(session, pane):
            guard leadFocus[session] == .focused, order.values.contains(where: { $0.contains(session) }) else { return }
            if panes[session] != nil, panes.contains(where: { $0.key != session && $0.value == pane && !guessed.contains($0.key) }) {
                return
            }
            panes = panes.filter { $0.value != pane }
            guessed = guessed.filter { panes[$0] != nil }
            guessed.remove(session)
            panes[session] = pane
        case let .guessedPane(session, pane):
            guard wantsGuess(session), !panes.values.contains(pane) else { return }
            panes[session] = pane
            guessed.insert(session)
        }
    }

    /// Whether a guess of the session's pane would count now: its lead has said nothing of its focus, and it is bound
    /// to a window, with agents and no pane.
    public func wantsGuess(_ session: SessionID) -> Bool {
        leadFocus[session, default: .unknown] == .unknown && working.contains(session) && panes[session] == nil
            && order.values.contains { $0.contains(session) }
    }

    /// A window that iTerm2 no longer has is closed: the binding forgets every window that is not in `open`, the
    /// windows iTerm2 has now, on screen or not, and the panes of the sessions it held. A closed window's Decks close,
    /// and its sessions bind again when they next get the focus. A minimized window, or one on another Space, is still
    /// open.
    public mutating func keep(windows open: Set<WindowNumber>) {
        order = order.filter { open.contains($0.key) }
        let bound = Set(order.values.joined())
        panes = panes.filter { bound.contains($0.key) }
        guessed = guessed.filter { panes[$0] != nil }
    }

    /// Every Deck that shows, by where it lies. A window or a pane with no entry has no Deck.
    public var shown: [DeckSpot: Shown] {
        var shown: [DeckSpot: Shown] = [:]
        for (window, sessions) in order {
            for session in sessions where working.contains(session) {
                if let pane = panes[session] { shown[.pane(pane)] = Shown(window: window, session: session) }
            }
            if let last = sessions.last, working.contains(last), panes[last] == nil {
                shown[.window(window)] = Shown(window: window, session: last)
            }
        }
        return shown
    }

    private mutating func bind(_ session: SessionID, to window: WindowNumber) {
        unbind(session, keepingPane: true)
        order[window, default: []].append(session)
    }

    private mutating func unbind(_ session: SessionID, keepingPane: Bool = false) {
        for window in order.keys {
            order[window]?.removeAll { $0 == session }
            if order[window]?.isEmpty == true { order[window] = nil }
        }
        if !keepingPane {
            panes[session] = nil
            guessed.remove(session)
        }
    }
}
