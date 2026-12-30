import Foundation

/// What the Deck's window needs of one session: its room's cards, and whether its terminal pane has the focus.
/// `DeckBinding` says where each Deck lies and whose cards it shows, from these and from iTerm2's front window and
/// focused pane. In a comment, a deck with a small d is this value, the type `Deck`. The Deck, with a capital, is the
/// strip of cards on screen, the type `WindowDeck`.
///
/// - `session`: the session id of the room's lead seat, the session the person runs. It stays the same while that
///   session lives, and each of its cards' keys starts with it. A `/clear` or a resume starts a new session, so a
///   new deck, and the old one leaves.
/// - `process`: the Claude Code process of the lead seat, which `DeckChoices` knows the session by. Nil when the kernel
///   gave no start for it.
/// - `focus`: `focused` when the pane of the lead or of one of its teammates in a pane of its own has the focus,
///   else `blurred` when one of them says it has not, else `unknown`: no seat of the room says, as on a build of
///   Claude Code that does not tell a mod. It says whether the person is in the room, which decides whose deck a
///   window shows.
/// - `leadFocus`: whether the lead's own pane has the focus, as the lead seat says, else `unknown`. A teammate's
///   pane is not the lead's, so this, and not `focus`, says when iTerm2's focused pane is the lead's.
/// - `cards`: as `Room.cards(for:at:)` makes them for the lead's seat. A room whose agents have all left has none.
public nonisolated struct Deck: Equatable, Sendable {
    public let session: String
    public let process: ProcessStamp?
    public let focus: Focus
    public let leadFocus: Focus
    public let cards: Cards

    /// A deck. With no `leadFocus`, the lead's is the room's, as in a room with no teammate in a pane.
    public init(session: String, process: ProcessStamp? = nil, focus: Focus, leadFocus: Focus? = nil, cards: Cards) {
        (self.session, self.process, self.focus, self.leadFocus, self.cards) = (session, process, focus, leadFocus ?? focus, cards)
    }
}

/// The newest deck of every room in the Room, each kept with the revisions of the seats it was made from, so that
/// the next making makes again only the decks of the rooms that changed.
public nonisolated struct Decks: Sendable {
    /// One deck for each room, in the order of their session ids. A session that holds no seat has none.
    public fileprivate(set) var all: [Deck] = []
    fileprivate var made: [String: (revisions: [Int], deck: Deck)] = [:]

    public init() {}
}

extension Room {
    /// The deck of every room at `now`. A deck of `last` whose room's seats have not changed since it was made is
    /// kept as it is, and only the others are made again: a post changes one room, and a seat that ends one or two.
    public func decks(after last: Decks, at now: Int64) -> Decks {
        var next = Decks()
        for root in roots.sorted(by: { $0.session.id < $1.session.id }) {
            let seats = [root] + panes(of: root)
            let revisions = seats.map(\.revision)
            let deck: Deck
            if let kept = last.made[root.session.id], kept.revisions == revisions {
                deck = kept.deck
            } else {
                let said = seats.map { $0.session.focus ?? .unknown }
                let focus: Focus = said.contains(.focused) ? .focused : said.contains(.blurred) ? .blurred : .unknown
                deck = Deck(session: root.session.id, process: root.session.process, focus: focus,
                            leadFocus: root.session.focus ?? .unknown, cards: cards(of: block(root, at: now)))
            }
            next.all.append(deck)
            next.made[root.session.id] = (revisions, deck)
        }
        return next
    }
}
