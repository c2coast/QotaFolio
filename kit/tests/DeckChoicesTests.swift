import Kit
import Testing

/// Whether a session's Deck may show, after what Settings says and what a person typed. Every row of the table is
/// worked out by hand from the rule: `/deck` turns the session's Deck over, `on` and `off` set it, and a session is
/// kept against the default only while it differs from it.
@Suite("The Deck's choices")
struct DeckChoicesTests {
    static let mine = ProcessStamp(pid: 700, started: 1_796_911_200_000_001)
    static let other = ProcessStamp(pid: 701, started: 1_796_911_200_000_002)

    static let on = "The Deck is on for this session. It shows over iTerm2 while agents work. /deck turns it off."
    static let off = "The Deck is off for this session. /deck turns it on."

    struct Row: Sendable, CustomTestStringConvertible {
        let byDefault: Bool, isAgainst: Bool, word: DeckWord
        let shows: Bool, endsAgainst: Bool
        var testDescription: String { "default \(byDefault ? "on" : "off"), \(isAgainst ? "against it" : "following it"), \(word)" }
    }

    static let rows = [
        Row(byDefault: true, isAgainst: false, word: .flip, shows: false, endsAgainst: true),
        Row(byDefault: true, isAgainst: false, word: .on, shows: true, endsAgainst: false),
        Row(byDefault: true, isAgainst: false, word: .off, shows: false, endsAgainst: true),
        Row(byDefault: true, isAgainst: true, word: .flip, shows: true, endsAgainst: false),
        Row(byDefault: true, isAgainst: true, word: .on, shows: true, endsAgainst: false),
        Row(byDefault: true, isAgainst: true, word: .off, shows: false, endsAgainst: true),
        Row(byDefault: false, isAgainst: false, word: .flip, shows: true, endsAgainst: true),
        Row(byDefault: false, isAgainst: false, word: .on, shows: true, endsAgainst: true),
        Row(byDefault: false, isAgainst: false, word: .off, shows: false, endsAgainst: false),
        Row(byDefault: false, isAgainst: true, word: .flip, shows: false, endsAgainst: false),
        Row(byDefault: false, isAgainst: true, word: .on, shows: true, endsAgainst: true),
        Row(byDefault: false, isAgainst: true, word: .off, shows: false, endsAgainst: false),
    ]

    @Test("A word for one session turns its Deck, says what it now is, and leaves every other session as it was", arguments: rows)
    func take(_ row: Row) {
        // The other session is against the default throughout, so its Deck does the opposite of the default.
        var choices = DeckChoices(byDefault: row.byDefault, against: row.isAgainst ? [Self.mine, Self.other] : [Self.other])
        let said = choices.take(row.word, for: Self.mine)
        #expect(said == (row.shows ? Self.on : Self.off))
        #expect(choices.shows(Self.mine) == row.shows)
        #expect(choices.against == (row.endsAgainst ? [Self.mine, Self.other] : [Self.other]))
        #expect(choices.shows(Self.other) == !row.byDefault)
        #expect(choices.byDefault == row.byDefault)
    }

    @Test("A session the kernel gave no start for follows the default")
    func noStamp() {
        #expect(DeckChoices(byDefault: true, against: [Self.mine]).shows(nil))
        #expect(!DeckChoices(byDefault: false, against: [Self.mine]).shows(nil))
    }

    @Test("A process that has the id of one that ended is another process, and follows the default")
    func reusedID() {
        let later = ProcessStamp(pid: 700, started: 1_796_997_600_000_001)
        #expect(DeckChoices(byDefault: true, against: [Self.mine]).shows(later))
    }

    @Test("Settings' switch, set to either answer, sets every session to it", arguments: [true, false], [true, false])
    func setDefault(was: Bool, set: Bool) {
        var choices = DeckChoices(byDefault: was, against: [Self.mine, Self.other])
        choices.set(byDefault: set)
        #expect([choices.shows(Self.mine), choices.shows(Self.other), choices.shows(nil)] == [set, set, set])
        #expect(choices == DeckChoices(byDefault: set))
    }

    @Test("Forgetting the processes that ended keeps the choices of the rest")
    func keep() {
        var choices = DeckChoices(byDefault: true, against: [Self.mine, Self.other])
        choices.keep { $0 == Self.other }
        #expect(choices == DeckChoices(byDefault: true, against: [Self.other]))
    }

    @Test("What a person types is nothing, on or off, and anything else is no word of /deck's")
    func words() {
        #expect(DeckWord(nil) == .flip)
        #expect(DeckWord("on") == .on)
        #expect(DeckWord("off") == .off)
        #expect(["", "ON", "on off", "toggle"].map { DeckWord($0) } == [nil, nil, nil, nil])
        #expect(DeckWord.usage == "Type /deck, /deck on or /deck off.")
    }
}
