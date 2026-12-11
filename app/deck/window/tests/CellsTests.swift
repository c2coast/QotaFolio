@testable import DeckWindow
import Testing

/// A row of `Pane.lines` holds one character for each cell, and a space after a wide character for its second cell.
@Suite("The cells that a text covers")
struct CellsTests {
    @Test("Each character of a row is a cell, and a wide character is already followed by the space of its second")
    func widths() {
        #expect(Cells.count("abc") == 3)
        #expect(Cells.count("") == 0)
        // 名 and 前 are each two cells, written as the pane gives them: 名, a space, 前, a space.
        #expect(Cells.count("名 前 ") == 4)
        #expect(Cells.count("日 本 語  x") == 8)
    }

    @Test("A text cut off after a wide character has lost its space, and the second cell is still covered")
    func cutAfterWide() {
        #expect(Cells.count("名") == 2)
        #expect(Cells.count("名 前") == 4)
        #expect(Cells.count("a名") == 3)
    }

    @Test("The marks of the rows are one cell each: they are narrow, and some are drawn wide in other fonts")
    func marks() {
        for mark in ["⏺", "◯", "⏸", "↓", "·", "─", "❯"] {
            #expect(Cells.count(mark) == 1, "\(mark)")
        }
    }

    @Test("An emoji drawn as a picture is two cells, and one drawn as text is one")
    func emoji() {
        #expect(Cells.count("😀 ") == 2)
        #expect(Cells.count("😀") == 2)
        #expect(Cells.count("\u{2764}\u{FE0F}") == 2)
        #expect(Cells.count("\u{2764}\u{FE0E}") == 1)
    }

    @Test("A character that joins the one before it adds no cell")
    func joining() {
        #expect(Cells.count("e\u{301}") == 1)
    }
}
