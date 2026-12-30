import Foundation
import Kit
import Testing

/// Every card of every recording, as Kit's account now says it: its label, its spoken value, its header's
/// note, and the batteries' hover text and spoken words. Each equals the recording's `says.txt`, which was
/// worked by hand. A card whose account has no battery has no words of one there, and `CardsTests` holds
/// which those are.
///
/// `RecordedCard` holds the numbers of each account, copied by hand from its `recording.json` and answers.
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
                .value: now.spoken, .note: now.note, .hover: bar.fill == nil ? "— \(bar.text)" : bar.text, .aloud: bar.spoken,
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
        "face": ["Personal: Weekly 47%", "Attilus: Weekly 62%", "Work: Weekly 37%", "Spare: Session 100%"],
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

    /// Of `twenty`, by hand from its `says.txt`: a card's `note:` line where it has one, "runs out" where its first row
    /// runs out and it has none, and nothing for the rest.
    @Test("A line's note speaks of the limit the line shows")
    func lineNotes() throws {
        let notes = try #require(RecordedCard.all["twenty"]).map(\.now).compactMap { now in now.lineNote.map { "\(now.account.name): \($0)" } }
        #expect(notes == [
            "Field notes and long-form writing for the spring catalogue: runs out Thu 23:45", "Weekend: Back at Thu 14:52",
            "Client site: As of Thu 13:27", "Family: As of Thu 14:00", "Night shift: As of Wed 21:30", "Support desk: As of Thu 14:00",
            "Experiments: Back at Thu 16:00", "Translations: As of Thu 13:13", "Old laptop: As of Wed 21:00",
        ])
    }
}
