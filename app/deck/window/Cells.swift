import Foundation

/// How many cells of a terminal's grid a text covers.
///
/// A grid holds one character in each cell, except that a wide character, such as a Chinese character or an emoji
/// drawn as a picture, covers two. The rows' columns are counted in cells, because a cell is what has a width on
/// the screen. A character that has no width of its own, such as an accent that joins the one before it, is one
/// character with that one and adds no cell.
public nonisolated enum Cells {
    /// The cells a text covers.
    public static func count(_ text: some StringProtocol) -> Int {
        text.reduce(0) { $0 + width(of: $1) }
    }

    /// The cells one character covers: 2 for a wide one and 1 for any other.
    public static func width(of character: Character) -> Int {
        let scalars = character.unicodeScalars
        guard let first = scalars.first else { return 0 }
        // An emoji selector says how the character before it is drawn: 16 as a picture, two cells, 15 as text, one.
        if scalars.contains("\u{FE0F}") { return 2 }
        if scalars.contains("\u{FE0E}") { return 1 }
        return isWide(first) ? 2 : 1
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
