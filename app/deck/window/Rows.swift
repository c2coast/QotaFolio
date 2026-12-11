import Foundation

/// Claude Code's agent rows in a pane's text, found by their shape.
///
/// The fullscreen renderer draws them at the foot of the pane. From the bottom up they are "↓ 1 more" when a sixth
/// agent runs, at most five agent rows, the row of the main loop, "⏺ main", a blank row, the mode line, any
/// status-line rows, and the lower rule of the prompt. The classic renderer draws the same rows right after the
/// transcript, with blank rows under them. An agent row is a mark, a name at the left, and a time at the right, with
/// the tokens after it when there are any: `  ◯ general-purpose  Time each step   16s · ↓ 30.0k tokens`. A
/// teammate's row has the time alone.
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
    /// The column where the leftmost time begins. Rows end at different columns when only some show tokens.
    public let timesBegin: Int

    public init(first: Int, last: Int, rule: Int, namesEnd: Int, timesBegin: Int) {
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
                timesBegin = min(timesBegin ?? .max, row.timesBegin)
            } else if !isMore(lines[index]) {
                break
            }
            last = index
        }
        guard let namesEnd, let timesBegin,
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
    /// longest run of times that the line ends with, when no gap is left.
    private static func agentRow(_ line: String) -> (namesEnd: Int, timesBegin: Int)? {
        let text = Array(trimmed(line))
        guard text.count > 6, text[0] == " ", text[1] == " ", text[2] != " ", text[3] == " ", text[4] != " " else { return nil }
        var words: [(start: Int, text: String, gap: Int)] = []
        var index = 4
        while index < text.count {
            let gapStart = index
            while index < text.count, text[index] == " " { index += 1 }
            let start = index
            while index < text.count, text[index] != " " { index += 1 }
            words.append((start, String(text[start..<index]), start - gapStart))
        }
        // The words of the time, from the end: `tokens`, a count, an arrow and a dot, then times.
        var from = words.count
        if words.last?.text == "tokens" {
            guard words.count >= 5, ["↓", "↑"].contains(words[words.count - 3].text), words[words.count - 4].text == "·" else { return nil }
            from -= 4
        }
        var begin: Int?
        var at = from - 1
        while at >= 1, isTime(words[at].text) {
            begin = at
            if words[at].gap >= 2 { break }
            at -= 1
        }
        guard let begin, begin >= 1 else { return nil }
        var nameEnd = words[begin].start
        while text[nameEnd - 1] == " " { nameEnd -= 1 }
        return (Cells.count(String(text[..<nameEnd])), Cells.count(String(text[..<words[begin].start])))
    }

    /// `16s`, `4m`, `2h`: digits and a unit.
    private static func isTime(_ word: String) -> Bool {
        guard let unit = word.last, "smh".contains(unit) else { return false }
        let digits = word.dropLast()
        return !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
