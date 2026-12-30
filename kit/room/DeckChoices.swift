/// Whether each session's Deck may be on screen: what Settings says for every session, and the sessions a person
/// turned against it by typing `/deck` or with the hide button on the Deck. A Deck that may show still shows only while
/// its session has agents.
///
/// A session is its Claude Code process, by its stamp, so a choice lasts as long as that Claude Code, unless Settings' switch is set meanwhile: through
/// a `/clear`, a reload of the plugin and a restart of the app. A choice is kept only as a session's place in
/// `against`, so one that equals the default cannot be written down, and that session follows Settings again.
public nonisolated struct DeckChoices: Equatable, Sendable {
    /// What Settings' switch says.
    public private(set) var byDefault: Bool
    /// The sessions whose Deck does the opposite.
    public private(set) var against: Set<ProcessStamp>

    public init(byDefault: Bool, against: Set<ProcessStamp> = []) {
        (self.byDefault, self.against) = (byDefault, against)
    }

    /// Whether the Deck of the session in this process may show. A process the kernel gave no start for has no stamp,
    /// and follows the default.
    public func shows(_ process: ProcessStamp?) -> Bool {
        guard let process else { return byDefault }
        return against.contains(process) ? !byDefault : byDefault
    }

    /// Settings' switch is set, and every session follows it.
    public mutating func set(byDefault: Bool) {
        self = DeckChoices(byDefault: byDefault)
    }

    /// Takes what a person typed in one session, and returns the sentence that says what its Deck now is.
    public mutating func take(_ word: DeckWord, for process: ProcessStamp) -> String {
        let on = switch word {
        case .flip: !shows(process)
        case .on: true
        case .off: false
        }
        if on == byDefault { against.remove(process) } else { against.insert(process) }
        return on
            ? "The Deck is on for this session. It shows over iTerm2 while agents work. /deck turns it off."
            : "The Deck is off for this session. /deck turns it on."
    }

    /// Forgets the choice of each process that no longer lives.
    public mutating func keep(where lives: (ProcessStamp) -> Bool) {
        against = against.filter(lives)
    }
}

/// What a person typed after `/deck`: nothing, which turns the session's Deck over, `on` or `off`.
public nonisolated enum DeckWord: Equatable, Sendable {
    case flip, on, off

    /// The answer to anything else.
    public static let usage = "Type /deck, /deck on or /deck off."

    public init?(_ said: String?) {
        switch said {
        case nil: self = .flip
        case "on": self = .on
        case "off": self = .off
        default: return nil
        }
    }
}
