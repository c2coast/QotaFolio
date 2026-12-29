import Foundation

/// `says.txt`: what the panel and the batteries say, worked by hand. `#` starts a comment. An unindented
/// line is a card's spoken label, and each indented line under it one sentence of its value, which the
/// card speaks joined by spaces, but for the lines that begin with one of three words. `note:` is the
/// card's header note, and a card without the line has none. `hover:` is what the batteries' hover text
/// says after the account's name, with a dash first when the battery is the outline alone. `aloud:` is
/// what their spoken words say after the name and a colon, without the full stop. A card whose account has
/// no battery, because five come before it, has neither line. Unindented, `hover:` and `aloud:` are what
/// the hover text and the spoken words end with, of the accounts with no battery. `list:` says the state
/// of the list, `missing`, `loaded` or `unreadable`, and is `loaded` when no line says it; `advisory:` is
/// the recovery advisory, as the panel says it; each `back:` is a spent limit that is back, in the alert's
/// words; and `batteries:` is what the batteries say when there is no account to draw.
///
/// The one reader of the file for the Swift tests: `CardsTests` holds the app to it, and Kit's
/// `RecordedCardsTests` holds the account now.
struct Says: Equatable {
    /// What is said of one account, beside its label.
    enum Line: String, CaseIterable {
        case value, note, hover, aloud
    }

    struct Card: Equatable, CustomStringConvertible {
        let label: String
        var lines: [Line: String] = [:]

        var description: String { "\(label) | " + Line.allCases.compactMap { lines[$0] }.joined(separator: " | ") }
    }

    struct Unreadable: Error, CustomStringConvertible {
        let description: String
    }

    var cards: [Card] = []
    var list = "loaded"
    var advisory: String?
    var back: [String] = []
    var batteries: String?
    /// What the batteries' hover text and spoken words say of the accounts with no battery.
    var rest: [Line: String] = [:]

    static func read(_ file: URL) throws -> Says {
        var says = Says()
        for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") {
            guard !line.hasPrefix("#"), !line.allSatisfy(\.isWhitespace) else { continue }
            let text = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix(" ") {
                guard let card = says.cards.indices.last else { throw Unreadable(description: "\(file.path): \(text) is under no card") }
                if let line = [Line.note, .hover, .aloud].first(where: { text.hasPrefix("\($0): ") }) {
                    says.cards[card].lines[line] = text.dropping("\(line): ")
                } else {
                    says.cards[card].lines[.value] = [says.cards[card].lines[.value], text].compactMap(\.self).joined(separator: " ")
                }
            } else if let line = [Line.hover, .aloud].first(where: { text.hasPrefix("\($0): ") }) {
                says.rest[line] = text.dropping("\(line): ")
            } else if text.hasPrefix("list: ") {
                says.list = String(text.dropFirst(6))
            } else if text.hasPrefix("advisory: ") {
                says.advisory = String(text.dropFirst(10))
            } else if text.hasPrefix("back: ") {
                says.back.append(String(text.dropFirst(6)))
            } else if text.hasPrefix("batteries: ") {
                says.batteries = String(text.dropFirst(11))
            } else {
                says.cards.append(Card(label: text))
            }
        }
        return says
    }
}

extension String {
    /// The text after `prefix`, or the whole of it when it does not start so.
    func dropping(_ prefix: String) -> String { hasPrefix(prefix) ? String(dropFirst(prefix.count)) : self }
}
