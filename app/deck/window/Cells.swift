import Foundation

/// How many cells of a terminal's grid the start of a row covers.
///
/// A row of `Pane.lines` holds one `Character` for each cell. iTerm2 writes a wide character, such as a Chinese
/// character or an emoji drawn as a picture, in two cells, and its text holds a placeholder for the second, which
/// the reader of panes turns into a space. So a wide character is followed by a space in the row, and the two
/// together are its two cells. A column is therefore the count of `Character`s before it, with one exception: a
/// text cut off after a wide character has lost that space, and its second cell is still covered.
public nonisolated enum Cells {
    /// The cells that a part of a row covers, from its first cell: its characters, and one more when it ends in a
    /// wide character, whose space is not in it.
    public static func count(_ text: some StringProtocol) -> Int {
        guard let last = text.last else { return 0 }
        return text.count + (isWide(last) ? 1 : 0)
    }

    /// Whether a character is drawn in two cells: East Asian Wide or Fullwidth, or an emoji drawn as a picture. An
    /// emoji selector says how the character before it is drawn: 16 as a picture, 15 as text.
    public static func isWide(_ character: Character) -> Bool {
        let scalars = character.unicodeScalars
        guard let first = scalars.first else { return false }
        if scalars.contains("\u{FE0F}") { return true }
        if scalars.contains("\u{FE0E}") { return false }
        return isWide(first)
    }

    /// Whether a scalar is wide: East Asian Wide or Fullwidth, or an emoji drawn as a picture without a selector.
    private static func isWide(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.isEmojiPresentation { return true }
        return wide.contains { $0.contains(scalar.value) }
    }

    /// The blocks of East Asian Wide and Fullwidth characters that the rows can meet.
    private static let wide: [ClosedRange<UInt32>] = [
        0x1100...0x115F, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xA000...0xA4CF,
        0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE6F, 0xFF00...0xFF60, 0xFFE0...0xFFE6,
        0x20000...0x2FFFD, 0x30000...0x3FFFD,
    ]
}
