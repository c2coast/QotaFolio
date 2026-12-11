@testable import DeckWindow
import Testing

@Suite("The cells that a text covers")
struct CellsTests {
    @Test("Each character is a cell, and a wide character is two")
    func widths() {
        #expect(Cells.count("abc") == 3)
        #expect(Cells.count("名前") == 4)
        #expect(Cells.count("日本語 x") == 8)
        #expect(Cells.count("") == 0)
    }

    @Test("The marks of the rows are one cell each: they are narrow, and some are drawn wide in other fonts")
    func marks() {
        for mark in ["⏺", "◯", "⏸", "↓", "·", "─", "❯"] {
            #expect(Cells.count(mark) == 1, "\(mark)")
        }
    }

    @Test("An emoji drawn as a picture is two cells, and one drawn as text is one")
    func emoji() {
        #expect(Cells.count("😀") == 2)
        #expect(Cells.count("\u{2764}\u{FE0F}") == 2)
        #expect(Cells.count("\u{2764}\u{FE0E}") == 1)
    }

    @Test("A character that joins the one before it adds no cell")
    func joining() {
        #expect(Cells.count("e\u{301}") == 1)
    }
}
