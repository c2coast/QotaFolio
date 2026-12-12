import Foundation

/// Words that another program said, quoted at the end of a line's sentence. The period follows the quote only when the
/// words have no end of their own, so `said: "Not found".` and `said: "Not found."` both read as one sentence.
func quoted(_ words: String) -> String {
    let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
    let end = words.last.map { ".!?".contains($0) } == true ? "" : "."
    return "\"\(words)\"\(end)"
}
