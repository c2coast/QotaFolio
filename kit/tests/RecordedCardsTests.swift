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
}
