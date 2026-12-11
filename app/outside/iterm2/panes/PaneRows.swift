import Foundation

/// Tells the text that iTerm2 gives for a pane into the pane's rows. It is pure.
///
/// What iTerm2 gives is one string for the whole buffer that it exposes: the scrollback and the screen, with a
/// newline after each row that ends in a hard line break, and none after a row that wraps into the next. A cell
/// that nothing wrote is a NUL, and trailing NULs of a row are left out. The second cell of a wide character is a NUL
/// as well, and it is not trailing, because iTerm2's own cell for it holds a code: its accessibility text gives
/// a NUL for any code in its private range, and the second cell of a wide character, `DWC_RIGHT`, is in it
/// (`iTermTextViewAccessibilityHelper.m`, `allText`). So a wide character is one `Character` and one NUL, and each
/// text unit of a row is one cell. Rows below the cursor that are empty are
/// left out at the end. So the rows of the screen are the hard lines from the screen's first row on, which are
/// exact as long as no line wraps, and a line that wraps shows as one line longer than the grid is wide.
public nonisolated enum PaneRows {
    /// The `rows` rows of the grid, the top row first, read from the row that starts at the UTF-16 offset `start`
    /// of `text`. A row after the last line, which iTerm2 leaves out, is an empty string. A NUL is a space, which makes a wide
    /// character followed by a space for its second cell, so that one `Character` of a row is one cell.
    ///
    /// The result is empty when the rows cannot be told exactly: when a line is longer than `columns` cells, which
    /// is a line that wraps, or when `start` is not in the text.
    public static func lines(in text: String, from start: Int, rows: Int, columns: Int) -> [String] {
        let units = text.utf16
        guard rows > 0, columns > 0, start >= 0, start <= units.count else { return [] }
        let tail = String(decoding: Array(units.dropFirst(start)), as: UTF16.self)
        var found: [String] = []
        for line in tail.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).prefix(rows) {
            let row = String(String.UnicodeScalarView(line.map { $0.value == 0 ? " " : $0 }))
            if row.count > columns { return [] }
            found.append(row)
        }
        return found + Array(repeating: "", count: rows - found.count)
    }

    /// The count of hard lines in the text: its newlines, and one.
    public static func hardLineCount(in text: String) -> Int {
        text.utf8.reduce(1) { $1 == 0x0A ? $0 + 1 : $0 }
    }
}
