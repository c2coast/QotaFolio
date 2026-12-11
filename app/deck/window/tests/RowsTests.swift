@testable import DeckWindow
import Testing

/// Every expected value is counted by hand in the fixture, with the line and the column from 0.
///
/// An agent row starts with two spaces, a mark and a space: `  ◯ general-purpose  ` is 21 cells. The names of the three
/// agents of `agents-3-w160` follow: "Time each step of the export" is 28 cells, so it ends at 49; "Read the exporter
/// code" is 22, so 43; and "Check what the docs say about batching" is 38, so 59. The longest ends at 59. A row's right
/// text ends two cells before the pane's edge, and the three are "28s · ↓ 30.0k tokens" of 20 cells, "28s · ↓ 8.0k tokens"
/// of 19 and "28s · ↓ 120.0k tokens" of 21. In a pane of 160 columns they begin at 158 - 20 = 138, 139 and 137.
@Suite("The agent rows in a pane's text")
struct RowsTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let screen: String
        let rows: AgentRows
        var testDescription: String { screen }
    }

    static let cases = [
        // One agent: the rows are the last two lines of 50. "Check the notes file" is 20 cells, 21 + 20 = 41. "16s · ↓ 30.0k tokens" is 20, 138.
        Case(screen: "agents-1-w160", rows: AgentRows(first: 48, last: 49, rule: 45, namesEnd: 41, timesBegin: 138)),
        // Three agents: main on line 46, the agents on 47 to 49, the lower rule on 43, the prompt on 44 and the upper rule on 41.
        // The leftmost time is the longest right text, 137.
        Case(screen: "agents-3-w160", rows: AgentRows(first: 46, last: 49, rule: 43, namesEnd: 59, timesBegin: 137)),
        // Six agents: five rows and "↓ 1 more" on the last line, 49. "Check the notes for charlie" is 27 cells, 21 + 27 = 48,
        // the longest of the five that show. Their right texts are "28s · ↓ 20.0k tokens" and its equals in length, so 138.
        Case(screen: "agents-6-w160", rows: AgentRows(first: 43, last: 49, rule: 40, namesEnd: 48, timesBegin: 138)),
        // 24 rows of 80 columns: the longest name, "Check what the docs say about batc…", is cut to fit and ends at 21 + 35 = 56.
        // Its time is a space after it: "28s · ↓ 120.0k tokens", 21 cells, begins at 78 - 21 = 57.
        Case(screen: "agents-3-w80", rows: AgentRows(first: 20, last: 23, rule: 17, namesEnd: 56, timesBegin: 57)),
        // 47 rows of 202 columns: the right edge is 200, so the longest right text begins at 200 - 21 = 179.
        Case(screen: "agents-3-w202", rows: AgentRows(first: 43, last: 46, rule: 40, namesEnd: 59, timesBegin: 179)),
        // The owner's pane, 43 rows of 206 columns: 204 - 21 = 183.
        Case(screen: "agents-3-w206-h43", rows: AgentRows(first: 39, last: 42, rule: 36, namesEnd: 59, timesBegin: 183)),
        // A teammate's row has a time alone: "8s" at 158 - 2 = 156. "team leaf" is 9 cells and "◯ leafmate  " is 14, so 23.
        Case(screen: "teammate-w160", rows: AgentRows(first: 48, last: 49, rule: 45, namesEnd: 23, timesBegin: 156)),
        // Two lines of status above the mode line: the lower rule is on 41, and the block is the same as with none.
        Case(screen: "status-2-w160", rows: AgentRows(first: 46, last: 49, rule: 41, namesEnd: 59, timesBegin: 137)),
        // The classic renderer: the block is on lines 23 to 26 of 50, with blank lines under it, and the rule on 20.
        Case(screen: "classic-3-w160", rows: AgentRows(first: 23, last: 26, rule: 20, namesEnd: 59, timesBegin: 137)),
    ]

    @Test("A recorded screen gives its block's lines, the column where the names end and the column where the times begin", arguments: cases)
    func recorded(_ found: Case) {
        #expect(AgentRows.find(in: Screen.lines(found.screen)) == found.rows)
    }

    @Test("A screen of a session with no agents has no rows")
    func noAgents() {
        // The three-agent screen with its main row and its agent rows gone: lines 46 to 49 blanked.
        var lines = Screen.lines("agents-3-w160")
        for line in 46...49 { lines[line] = "" }
        #expect(AgentRows.find(in: lines) == nil)
        #expect(AgentRows.find(in: []) == nil)
    }

    @Test("A main row with no agent rows under it is no block")
    func mainAlone() {
        var lines = Screen.lines("agents-3-w160")
        for line in 47...49 { lines[line] = "" }
        #expect(AgentRows.find(in: lines) == nil)
    }

    @Test("Text under the rows makes a block stale, and nothing is found")
    func textUnder() {
        var lines = Screen.lines("classic-3-w160")
        lines[30] = "  ⏺ something that was said afterwards"
        #expect(AgentRows.find(in: lines) == nil)
    }

    @Test("Rows with no prompt rule above them are no block")
    func noRule() {
        // The rules of the six-agent screen are on lines 38 and 40, and the main row is on 43. With both gone, no rule
        // lies within eight lines above the main row.
        var lines = Screen.lines("agents-6-w160")
        for line in [38, 40] { lines[line] = "" }
        #expect(AgentRows.find(in: lines) == nil)
    }

    @Test("A main row that an old frame left higher up is not the block: the last one counts")
    func lastMain() {
        // The three-agent screen's block, from its rule on 43 to its last row on 49, is copied over lines 0 to 6 above it.
        var lines = Screen.lines("agents-3-w160")
        let copy = Array(lines[43...49])
        lines.replaceSubrange(0..<7, with: copy)
        #expect(AgentRows.find(in: lines)?.first == 46)
    }

    /// The foot of a pane around one agent row: a prompt's rules, a mode line and the main row.
    static func foot(_ row: String) -> [String] {
        [
            "────────────────────────────────",
            "❯",
            "────────────────────────────────",
            "  ⏸ mode line",
            "",
            "  ⏺ main",
            row,
        ]
    }

    @Test("A wide character is followed by a space for its second cell, so a column is the count of characters before it")
    func wideNames() {
        // As the pane's rows give it: the mark and its spaces are 4 cells, "日本語" is three wide characters, each with its
        // space, 6 cells, two spaces, "名前" 4 cells, and ten spaces. So the names end at 4 + 6 + 2 + 4 = 16, and "3s" begins
        // at 16 + 10 = 26. Counting each wide character as two would have said 22 and 32.
        let row = "  ◯ " + "日 本 語 " + "  " + "名 前 " + String(repeating: " ", count: 10) + "3s"
        #expect(row.count == 28)
        #expect(AgentRows.find(in: Self.foot(row)) == AgentRows(first: 5, last: 6, rule: 2, namesEnd: 16, timesBegin: 26))
    }

    @Test("A name that ends in a wide character ends after its second cell, which the end of the text leaves out")
    func wideAtTheEnd() {
        // "  ◯ plan  " is 10 cells, "日本" 4 more, so the names end at 14. Three spaces follow, so "8s" begins at 17. The
        // characters before the names' end are 13, because the second cell of 本 is a space that the end drops.
        let row = "  ◯ plan  " + "日 本 " + "   " + "8s"
        #expect(AgentRows.find(in: Self.foot(row)) == AgentRows(first: 5, last: 6, rule: 2, namesEnd: 14, timesBegin: 17))
    }

    @Test("Times of minutes and hours are read, and a name that ends in a time of its own is still a name")
    func longTimes() {
        // "  ◯ build 2m" is 12 cells of name, then a gap of 8 spaces, so "1h 5m · ↑ 1.2M tokens" begins at 20.
        let lines = [
            "────────",
            "❯",
            "────────",
            "  ⏺ main",
            "  ◯ build 2m        1h 5m · ↑ 1.2M tokens",
        ]
        #expect(AgentRows.find(in: lines) == AgentRows(first: 3, last: 4, rule: 2, namesEnd: 12, timesBegin: 20))
    }
}
