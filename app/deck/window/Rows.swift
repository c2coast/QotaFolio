import Foundation

/// Claude Code's agent rows in a pane's text, found by their shape.
///
/// The fullscreen renderer draws them at the foot of the pane. From the bottom up they are "↓ 1 more" when a sixth
/// agent runs, at most five agent rows, fewer in a short pane, the row of the main loop, "⏺ main", a blank row, the mode line, any
/// status-line rows, and the lower rule of the prompt. The classic renderer draws the same rows right after the
/// transcript, with blank rows under them. An agent row is a mark, a name at the left, and a time at the right, with
/// the tokens after it when there are any: `  ◯ general-purpose  Time each step   16s · ↓ 30.0k tokens`. A
/// teammate's row has the time alone. A narrow pane fits each row to its width: it cuts the name and the right text
/// with `…`, and drops the time when even a cut name leaves no room, as `  ◯ general-p…`. The block is the same.
///
/// The rows are found by that shape wherever they are, and not by where the pane's foot is. A screen that holds
/// no such block gives nothing, and the Deck is then at the pane's bottom right. Lines count from 0 at the top, and
/// columns count from 0 at the left, both in cells (`Cells`). A row holds one character for each cell, and a wide
/// character is followed by a space for its second cell, as `Pane.lines` says.
public nonisolated struct AgentRows: Equatable, Sendable {
    /// The line of the main row, the top of the block.
    public let first: Int
    /// The line of the block's last row: its last agent row, or "↓ n more" when that follows them.
    public let last: Int
    /// The line of the prompt's lower rule, which the Deck never covers: the nearest rule above the main row.
    public let rule: Int
    /// The column where the longest name ends: one past its last cell.
    public let namesEnd: Int
    /// The column where the leftmost time begins, or nil when no row shows a time. Rows end at different columns when
    /// only some show tokens.
    public let timesBegin: Int?

    public init(first: Int, last: Int, rule: Int, namesEnd: Int, timesBegin: Int?) {
        self.first = first
        self.last = last
        self.rule = rule
        self.namesEnd = namesEnd
        self.timesBegin = timesBegin
    }

    /// How far above the main row the prompt's lower rule may be: a mode line, a blank row, and status lines.
    private static let reach = 8

    /// The rows in a pane's visible lines, or nil when the lines hold no block of that shape.
    ///
    /// The block is the last main row with agent rows under it, and nothing but blank rows under those. A rule of
    /// the prompt must lie within a few lines above the main row.
    public static func find(in lines: [String]) -> AgentRows? {
        guard let first = lines.lastIndex(where: isMain) else { return nil }
        var last = first
        var namesEnd: Int?
        var timesBegin: Int?
        for index in lines.indices.dropFirst(first + 1) {
            if let row = agentRow(lines[index]) {
                namesEnd = max(namesEnd ?? 0, row.namesEnd)
                if let begins = row.timesBegin { timesBegin = min(timesBegin ?? .max, begins) }
            } else if !isMore(lines[index]) {
                break
            }
            last = index
        }
        guard let namesEnd,
              lines.indices.dropFirst(last + 1).allSatisfy({ lines[$0].allSatisfy(\.isWhitespace) }),
              let rule = (max(0, first - reach)..<first).last(where: { isRule(lines[$0]) })
        else { return nil }
        return AgentRows(first: first, last: last, rule: rule, namesEnd: namesEnd, timesBegin: timesBegin)
    }

    /// `  ⏺ main`: two spaces, one mark, a space, and the word.
    private static func isMain(_ line: String) -> Bool {
        let text = Array(trimmed(line))
        return text.count == 8 && text[0] == " " && text[1] == " " && text[2] != " " && String(text[3...]) == " main"
    }

    /// `  ↓ 3 more`: two spaces, an arrow, a count, and the word.
    private static func isMore(_ line: String) -> Bool {
        let text = trimmed(line)
        guard text.hasPrefix("  ↓ "), text.hasSuffix(" more") else { return false }
        let count = text.dropFirst(4).dropLast(5)
        return !count.isEmpty && count.allSatisfy(\.isNumber)
    }

    /// A line of nothing but rule marks, at least four of them: the prompt's rules.
    private static func isRule(_ line: String) -> Bool {
        let text = trimmed(line)
        return text.count >= 4 && text.allSatisfy { $0 == "─" }
    }

    private static func trimmed(_ line: String) -> String {
        String(line.reversed().drop(while: \.isWhitespace).reversed())
    }

    /// One agent row's columns, or nil when the line is not one.
    ///
    /// It is two spaces, a mark, a space, a name, and at the right a time: `16s`, or `1m 5s`, with ` · ↓ 30.0k tokens`
    /// after it. The time starts at the word after the last gap of two spaces or more, or at the first word of the
    /// longest run of times before the tokens, when no gap is left. A narrow pane cuts the row with `…`: Claude Code
    /// cuts the name, then the end of the right text, as far as `28…`, and drops the time when even a cut name leaves
    /// no room. A cut right text is still a time. A row with no time left has its name to its end, and is an agent row only when its
    /// mark is an agent's, because a line of the transcript also starts with a mark and a word.
    private static func agentRow(_ line: String) -> (namesEnd: Int, timesBegin: Int?)? {
        let text = Array(trimmed(line))
        guard text.count > 4, text[0] == " ", text[1] == " ", text[2] != " ", text[3] == " ", text[4] != " " else { return nil }
        var words: [(start: Int, text: String, gap: Int)] = []
        var index = 4
        while index < text.count {
            let gapStart = index
            while index < text.count, text[index] == " " { index += 1 }
            let start = index
            while index < text.count, text[index] != " " { index += 1 }
            words.append((start, String(text[start..<index]), start - gapStart))
        }
        var begin: Int?
        var at = words.count - tail(words.map(\.text)) - 1
        while at >= 1, isTime(words[at].text) || at == words.count - 1 && isCutTime(words[at].text) {
            begin = at
            if words[at].gap >= 2 { break }
            at -= 1
        }
        guard let begin else { return marks.contains(text[2]) ? (Cells.count(String(text)), nil) : nil }
        var nameEnd = words[begin].start
        while text[nameEnd - 1] == " " { nameEnd -= 1 }
        return (Cells.count(String(text[..<nameEnd])), Cells.count(String(text[..<words[begin].start])))
    }

    /// The marks of an agent row: an agent that works, waits or is done.
    private static let marks: Set<Character> = ["◯", "○", "●", "◉", "◐", "◑", "◒", "◓"]

    /// How many words at the end of a row follow its times: ` · ↓ 30.0k tokens`, four, or the first of them up to a
    /// word cut with `…`, or none.
    private static func tail(_ words: [String]) -> Int {
        let after: [(String) -> Bool] = [{ $0 == "·" }, { $0 == "↓" || $0 == "↑" }, { !$0.isEmpty && $0.allSatisfy { $0.isNumber || ".kKMB".contains($0) } }, { $0 == "tokens" }]
        for count in stride(from: min(after.count, words.count - 1), through: 1, by: -1) {
            let end = Array(words.suffix(count))
            let whole = (0..<count - 1).allSatisfy { after[$0](end[$0]) }
            let last = end[count - 1]
            if whole, count == after.count ? after[count - 1](last) : isCut(last, of: after[count - 1]) { return count }
        }
        return 0
    }

    /// Whether `word` is a word cut with `…` whose part before the cut is a start of a word that `whole` accepts: `30.0…`
    /// of a count, `↓…` of an arrow, `tok…` of the word, or `…` alone, of any word.
    private static func isCut(_ word: String, of whole: (String) -> Bool) -> Bool {
        guard word.hasSuffix("…") else { return false }
        let kept = String(word.dropLast())
        return kept.isEmpty || whole(kept) || "tokens".hasPrefix(kept)
    }

    /// `28…` or `28s…`: a time cut at the pane's edge, digits and perhaps a unit.
    private static func isCutTime(_ word: String) -> Bool {
        guard word.hasSuffix("…") else { return false }
        let kept = word.dropLast()
        let digits = kept.last.map { "smh".contains($0) } == true ? kept.dropLast() : kept
        return !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// `16s`, `4m`, `2h`: digits and a unit.
    private static func isTime(_ word: String) -> Bool {
        guard let unit = word.last, "smh".contains(unit) else { return false }
        let digits = word.dropLast()
        return !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
