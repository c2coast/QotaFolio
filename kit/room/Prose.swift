import Foundation

// Prose as a card says it: plain text in whole sentences. A `said` line comes from the mod already plain, on one
// line and cut at a sentence end, so only its tables are left to undo. The tail of a block being written comes
// as Claude wrote it, markdown and all, and may start in the middle of the block.

/// Text as a card shows it: on one line, its markdown marks gone and its tables' cells joined.
func plain(_ text: String) -> String { tables(unmark(text)) }

/// A table's cells joined by ` · `: a row of dashes goes, and each bar between two cells is a dot.
func tables(_ text: String) -> String {
    guard text.contains("|") else { return oneLine(text) }
    var text = text
    // The mod flattens a table to one line, and its first bar follows the words before it. When those words end a
    // sentence or a heading's colon, the bar is the table's left edge and joins nothing, so no dot may lead the cells.
    if let edge = text.firstMatch(of: /[.!?:。！？][”’)\]"]?\s+(\|)/), !text[..<edge.range.lowerBound].contains("|") {
        text.removeSubrange(edge.1.startIndex..<edge.1.endIndex)
    }
    let joined = text.replacing(/\|[\s:|\-]*\|/, with: " · ").replacing(/\s*\|\s*/, with: " · ").replacing(/(\s·)+/, with: " ·")
    return oneLine(joined).trimmingCharacters(in: CharacterSet(charactersIn: "· "))
}

/// The block being written, as its sentences. When the Room holds only the block's tail, the tail starts in the
/// middle of the block. Up to a code fence that the tail closes goes, and what follows the fence starts whole.
/// Else its first sentence is partial, and goes when another follows it.
func writingProse(_ writing: AgentSaid.Writing) -> [String]? {
    guard let tail = writing.tail else { return nil }
    // The head is the block's start on one line. A tail that starts with it is the whole block.
    var partial = !oneLine(tail).hasPrefix(writing.head ?? "")
    var raw = tail
    if partial, raw.ranges(of: "```").count % 2 == 1, let fence = raw.firstRange(of: "```") {
        raw.removeSubrange(raw.startIndex..<fence.upperBound)
        partial = false
    }
    var said = sentences(plain(raw))
    if partial, said.count > 1 { said.removeFirst() }
    return said.isEmpty ? nil : said
}

/// Text without its markdown marks, read as the mod's `unmark` in `plugin/mod/lines.ts` reads them: a mark goes
/// only where markdown would read it as one. A heading's, a quote's or a list item's mark at a line's start goes;
/// emphasis and code as a matched pair at a word's edges keep their words; a link keeps its text; a fenced block
/// goes, being code and no sentence. Identifiers, paths, numbers and lone signs stay as written.
func unmark(_ text: String) -> String {
    var spans: [String] = []
    var out = text.replacing(/```[\s\S]*?(?:```|$)/, with: " ")
    out = out.replacing(/^[ \t]*(?:#{1,6}[ \t]+|(?:>[ \t]+)+|[-*+][ \t]+)/.anchorsMatchLineEndings(), with: "")
    out = out.replacing(/`([^`\n]+)`/) { match in
        spans.append(String(match.1))
        return "\u{E000}\(spans.count - 1)\u{E001}"
    }
    out = out.replacing(/\[([^\]\n]+)\]\([^)\s]+\)/) { String($0.1) }
    let pair = /(^|[\s(\[{"'“‘])(\*\*|__|~~|\*|_)(\S(?:[^\n]*?\S)?)\2(?=$|[\s)\]}"'”’,;:!?]|[.…](?:\s|$))/
    for _ in 0..<3 {
        let next = out.replacing(pair) { "\($0.1)\($0.3)" }
        if next == out { break }
        out = next
    }
    for (i, span) in spans.enumerated() { out = out.replacing("\u{E000}\(i)\u{E001}", with: span) }
    return out
}
