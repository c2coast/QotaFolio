import Foundation
import Kit
import Testing

/// Every card of every recording, as Kit's account now says it: its label, its spoken value, its header's
/// note, and the batteries' hover text and spoken words. Each equals the recording's `says.txt`, which was
/// worked by hand. A card whose account has no battery has no words of one there, and `CardsTests` holds
/// which those are.
///
/// `RecordedCard` holds the numbers of each account, copied by hand from its `recording.json` and answers, or worked out
/// by hand where the entry says so.
@Suite("The recordings' cards")
struct RecordedCardsTests {
    static let recordings = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "recordings/usage")

    /// Each recording whose `says.txt` has a card.
    static let named = try! FileManager.default.contentsOfDirectory(atPath: recordings.path).sorted().filter { name in
        let file = recordings.appending(path: "\(name)/says.txt")
        return try FileManager.default.fileExists(atPath: file.path) && !Says.read(file).cards.isEmpty
    }

    @Test("Kit says each card, its header's note and its batteries' words as says.txt does", arguments: named)
    func cards(name: String) throws {
        let says = try Says.read(Self.recordings.appending(path: "\(name)/says.txt"))
        let cards = try #require(RecordedCard.all[name], "the numbers of \(name)'s accounts are not here")
        #expect(cards.map(\.now.label) == says.cards.map(\.label))
        for (card, pinned) in zip(cards, says.cards) {
            let now = card.now, bar = now.menuBar
            let said: [Says.Line: String?] = [
                .value: now.spoken, .note: now.note?.words, .hover: bar.fill == nil ? "— \(bar.text)" : bar.text, .aloud: bar.spoken,
            ]
            let hasBattery = pinned.lines[.hover] != nil || pinned.lines[.aloud] != nil
            for line in Says.Line.allCases where hasBattery || line == .value || line == .note {
                #expect(said[line] == .some(pinned.lines[line]), "\(name) | \(pinned.label) | \(line)")
            }
        }
    }

    /// The limit each card shows as one line, by its title and its percent, read by hand off the recording's `says.txt`:
    /// the card's first row, and where the card says "Spent, back at", the row that resets at that time. Old laptop's week
    /// is spent and it needs a sign-in, so it is not back at a reset and shows its first row, which is that week. A card
    /// with no row shows none.
    static let lines: [String: [String]] = [
        "face": ["Personal: Weekly 47%", "Venture: Weekly 62%", "Work: Weekly 37%", "Spare: Session 100%"],
        "mixed": ["Personal Claude: Session 100%", "Work ChatGPT: Weekly 37%", "Research Claude: Weekly 22%", "Family ChatGPT: Weekly 74%",
                  "Archive Claude: Weekly 53%"],
        "twenty": ["Personal: Weekly 47%", "Work: Weekly 37%", "Field notes and long-form writing for the spring catalogue: Weekly 62%",
                   "Weekend: Session 100%", "Research: Weekly 22%", "Archive: Weekly 53%", "Client site: Weekly 55%", "Spare: Weekly 40%",
                   "Family: Weekly 74%", "Night shift: Weekly 22%", "Agency: 30 days 36%", "Support desk: Weekly 37%",
                   "Experiments: Session 100%", "Sandbox: none", "Translations: Weekly 62%", "Newsletter: Weekly 5%", "Backup: none",
                   "Old laptop: Weekly 100%", "Workshop: none", "Studio: none"],
    ]

    @Test("A line shows the spent limit its account waits for, else the account's first", arguments: lines.keys.sorted())
    func lineRow(name: String) throws {
        let shown = try #require(RecordedCard.all[name]).map(\.now).map { now in
            guard let row = now.lineRow, case .read(let read) = row.state else { return "\(now.account.name): none" }
            return "\(now.account.name): \(row.title) \(read.percent)"
        }
        #expect(shown == Self.lines[name])
    }

    /// Of these four recordings, the cards whose line names its limit, by hand off each one's `says.txt`: the ones whose
    /// bar is not `Weekly`. After the word, what the card's spoken sentence says of that limit, copied from `says.txt`.
    static let words: [String: [String]] = [
        "face": ["Spare: Session | Session, 100% used,"],
        "mixed": ["Personal Claude: Session | Session, 100% used,"],
        "other-length": ["Client: 30 days | 30 days, 36% used,"],
        "twenty": ["Weekend: Session | Session, 100% used,", "Agency: 30 days | 30 days, 36% used,",
                   "Experiments: Session | Session, 100% used,"],
    ]

    @Test("A line names its limit when the bar is not the week, in the row's own word, and VoiceOver says it with its percent",
          arguments: words.keys.sorted())
    func lineWord(name: String) throws {
        let named = try #require(RecordedCard.all[name]).map(\.now).compactMap { now -> String? in
            guard let word = now.lineWord else { return nil }
            let said = now.spoken.components(separatedBy: ". ").first { $0.hasPrefix("\(word), ") } ?? "nothing"
            return "\(now.account.name): \(word) | " + said.components(separatedBy: " used,").prefix(1).joined() + " used,"
        }
        #expect(named == Self.words[name])
    }

    /// Of `twenty`, by hand from its `says.txt`: a card's `note:` line where it has one, "runs out" where its first row
    /// runs out and it has none, and nothing for the rest. "Back at" and "runs out" warn, and "As of" only says a time.
    @Test("A line's note speaks of the limit the line shows, and only one that warns is a warning")
    func lineNotes() throws {
        let notes = try #require(RecordedCard.all["twenty"]).map(\.now).compactMap { now in
            switch now.lineNote {
            case .warning(let words): "\(now.account.name) | warning | \(words)"
            case .readAt(let words): "\(now.account.name) | \(words)"
            case nil: nil
            }
        }
        #expect(notes == [
            "Field notes and long-form writing for the spring catalogue | warning | runs out Thu 23:45", "Weekend | warning | Back at Thu 14:52",
            "Client site | As of Thu 13:27", "Family | As of Thu 14:00", "Night shift | As of Wed 21:30", "Support desk | As of Thu 14:00",
            "Experiments | warning | Back at Thu 16:00", "Translations | As of Thu 13:13", "Old laptop | As of Wed 21:00",
        ])
    }
}
