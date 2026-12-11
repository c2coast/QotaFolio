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
    /// A session's pane gets or loses the focus, or its build cannot tell.
    case focus(SessionID, Focus)
    /// A session has its first agent, after having none.
    case firstAgent(SessionID)
    /// A session has no agents left.
    case noAgents(SessionID)
    /// A session ends.
    case ended(SessionID)
}

/// One Deck for each iTerm2 window, and which session's cards it shows.
///
/// - A session binds to iTerm2's front window when it gets the focus while iTerm2 is the active app. A session that
///   says `unknown`, or has said nothing, binds at its first agent instead, to iTerm2's front window then, unless a
///   session that says its focus is bound there: a build that cannot tell, or a session with no terminal, never takes
///   the Deck from a session that can. A session that is bound to a window and gets the focus in another is bound to
///   the other.
/// - A window's Deck shows the session that last had the focus in it, while that session has agents. When the focus
///   moves to a session of the window that has no agents, the Deck hides, and it shows again when that session has
///   agents or an earlier one gets the focus back.
/// - When iTerm2 stops being the active app, every pane says blurred. A blur changes nothing: the window keeps its
///   session and its Deck.
/// - A session that ends leaves its window's order, so the session that had the focus before it is the last again.
///   This is a reading of "last had the focus": it shows that session's Deck when it has agents, even if the post that
///   says its pane has the focus has not come yet.
public nonisolated struct DeckBinding: Equatable, Sendable {
    private var focus: [SessionID: Focus] = [:]
    private var working: Set<SessionID> = []
    /// For each window the sessions bound to it, from the one that had the focus longest ago to the one that last had it.
    private var order: [WindowNumber: [SessionID]] = [:]

    public init() {}

    public mutating func apply(_ event: SessionEvent, in world: World) {
        switch event {
        case let .focus(session, state):
            focus[session] = state
            if state == .focused, world.itermIsActive, let window = world.front { bind(session, to: window) }
        case let .firstAgent(session):
            working.insert(session)
            if focus[session, default: .unknown] == .unknown, let window = world.front,
               order[window, default: []].allSatisfy({ focus[$0, default: .unknown] == .unknown }) {
                bind(session, to: window)
            }
        case let .noAgents(session):
            working.remove(session)
        case let .ended(session):
            working.remove(session)
            focus[session] = nil
            unbind(session)
        }
    }

    /// A window that iTerm2 no longer has is closed: the binding forgets every window that is not in `open`, the
    /// windows iTerm2 has now, on screen or not. A closed window's Deck closes, and its sessions bind again when they
    /// next get the focus. A minimized window, or one on another Space, is still open.
    public mutating func keep(windows open: Set<WindowNumber>) {
        order = order.filter { open.contains($0.key) }
    }

    /// The session whose cards each window's Deck shows. A window with no entry has no Deck.
    public var shown: [WindowNumber: SessionID] {
        order.compactMapValues { sessions in sessions.last.flatMap { working.contains($0) ? $0 : nil } }
    }

    private mutating func bind(_ session: SessionID, to window: WindowNumber) {
        unbind(session)
        order[window, default: []].append(session)
    }

    private mutating func unbind(_ session: SessionID) {
        for window in order.keys {
            order[window]?.removeAll { $0 == session }
            if order[window]?.isEmpty == true { order[window] = nil }
        }
    }
}
