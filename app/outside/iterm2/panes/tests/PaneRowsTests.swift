import Foundation
@testable import Panes
import Testing

/// The rows told from iTerm2's text, on texts written by hand in iTerm2's form: a newline after each row that ends
/// hard, none after a row that wraps, a NUL for a cell nothing wrote, and no row after the last that holds a cell.
@Suite("The rows of a pane")
struct PaneRowsTests {
    @Test("each hard line is a row, and a blank row is empty")
    func hardLines() {
        #expect(PaneRows.lines(in: "ab\n\ncd", from: 0, rows: 3, columns: 5) == ["ab", "", "cd"])
    }

    @Test("rows that iTerm2 left out at the end are empty strings")
    func padded() {
        #expect(PaneRows.lines(in: "ab\ncd", from: 0, rows: 4, columns: 5) == ["ab", "cd", "", ""])
        #expect(PaneRows.lines(in: "", from: 0, rows: 2, columns: 5) == ["", ""])
    }

    @Test("a cell that nothing wrote is a space, so a column is where it was")
    func nulCells() {
        #expect(PaneRows.lines(in: "a\u{0}\u{0}b\nc", from: 0, rows: 2, columns: 5) == ["a  b", "c"])
    }

    @Test("a row keeps its trailing blanks")
    func trailingBlanks() {
        #expect(PaneRows.lines(in: "ab  \ncd", from: 0, rows: 2, columns: 5) == ["ab  ", "cd"])
    }

    @Test("the rows start where the screen starts, after the scrollback")
    func afterScrollback() {
        // "old1\n" and "old2\n" are ten UTF-16 units.
        let text = "old1\nold2\nab\ncd\nef"
        #expect(PaneRows.lines(in: text, from: 10, rows: 3, columns: 5) == ["ab", "cd", "ef"])
    }

    @Test("a screen scrolled up shows the first rows of the tail only")
    func scrolledUp() {
        #expect(PaneRows.lines(in: "ab\ncd\nef\ngh", from: 0, rows: 2, columns: 5) == ["ab", "cd"])
    }

    @Test("a line wider than the grid is a line that wraps, and the rows are not told")
    func wrapped() {
        #expect(PaneRows.lines(in: "abcdefgh\nij", from: 0, rows: 2, columns: 5).isEmpty)
        #expect(PaneRows.lines(in: "abcde\nij", from: 0, rows: 2, columns: 5) == ["abcde", "ij"])
    }

    @Test("a wide character is two cells: itself and the space of its second")
    func wide() {
        #expect(PaneRows.lines(in: "世\u{0}ab", from: 0, rows: 1, columns: 4) == ["世 ab"])
        #expect(PaneRows.lines(in: "世\u{0}ab", from: 0, rows: 1, columns: 3).isEmpty)
    }

    @Test("a character with a combining mark is one cell")
    func combining() {
        #expect(PaneRows.lines(in: "e\u{301}x", from: 0, rows: 1, columns: 2) == ["e\u{301}x"])
    }

    @Test("a start outside the text tells nothing")
    func outside() {
        #expect(PaneRows.lines(in: "ab", from: 3, rows: 1, columns: 5).isEmpty)
        #expect(PaneRows.lines(in: "ab", from: -1, rows: 1, columns: 5).isEmpty)
        #expect(PaneRows.lines(in: "ab", from: 0, rows: 0, columns: 5).isEmpty)
    }

    @Test("hard lines are the newlines and one")
    func count() {
        #expect(PaneRows.hardLineCount(in: "") == 1)
        #expect(PaneRows.hardLineCount(in: "a\nb\n") == 3)
    }
}
