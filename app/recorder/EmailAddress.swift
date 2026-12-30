import CryptoKit
import Foundation
internal import GRDB

/// An email address inside a provider's answer, which the store does not keep.
///
/// An address is an at sign with a name before it and a domain after it. The name is the run of letters, digits and
/// `. _ - + % ' ! $ * ^ ~` and the backtick that ends at the at sign, from its first letter or digit. The domain is two
/// labels or more with a dot between each two. Its last label starts with a letter and has two characters or more. Letters
/// are those of any script. So `person@localhost` and `swift@6.4.4` are no addresses, and a picture named `logo@2x.png` is
/// taken for one, because nothing in its shape says otherwise. A name does not reach back over `/ = ? & # { } |`, which an
/// address may hold and almost none does, because a link writes them before one: `?email=person@example.com`.
///
/// A character counts the same in each of its three spellings: written plainly, as JSON's `\u0040` or as a link's `%40`.
/// What is cut out never starts or ends inside an escape. So a JSON answer stays JSON where a letter of an escape, as the
/// `n` of `\n`, stands right before the address.
///
/// The address is replaced by `[email removed]`, the same for every address, so two answers that differ only in the
/// address become one, and two addresses that are keys of one JSON object become one key. The replacement holds nothing
/// that JSON escapes and is no address itself. Every other byte stays.
///
/// These are the limits of what is found:
/// - An address spelled through two layers is not found: a link inside a link, `%2540`, or JSON kept as text inside JSON,
///   `\\u0040`. A plain address in such an inner JSON is found, but a letter of an inner escape right before it, as the
///   `n` of `\\n`, is taken with it. The answer stays JSON, and its inner text is left with a broken escape.
/// - Text with no space or mark between it and the address, as Chinese and Japanese are written, is taken with the address.
/// - A name in quotes, `"a person"@example.com`, a domain that is a number in brackets, `person@[192.0.2.1]`, and a name
///   that ends in an invisible character are not found.
/// - An address that a page writes in HTML's character references, or hides from machines in another way, is not found.
nonisolated enum EmailAddress {
    static let replacement = "[email removed]"

    /// Each spelling of the at sign. An answer with none of them holds no address, and is not read further.
    static let atSigns = ["@", #"\u0040"#, "%40"]

    /// The answer with no address in it. One that holds none comes back as it is.
    static func removed(from answer: Data) -> Data {
        guard atSigns.contains(where: { answer.range(of: Data($0.utf8)) != nil }) else { return answer }
        let bytes = [UInt8](answer)
        let characters = characters(of: bytes)
        var kept = Data(), copied = 0, floor = 0
        for at in characters.indices where characters[at].kind == .at && at >= floor {
            guard let first = nameStart(before: at, from: floor, in: characters), let end = domainEnd(after: at, in: characters) else { continue }
            kept += bytes[copied..<characters[first].start]
            kept += Data(replacement.utf8)
            copied = end < characters.count ? characters[end].start : bytes.count
            floor = end
        }
        return copied == 0 ? answer : kept + bytes[copied...]
    }

    private static func nameStart(before at: Int, from floor: Int, in characters: [Character]) -> Int? {
        let run = characters[floor..<at].reversed().prefix { ![.at, .other].contains($0.kind) }.count
        return characters[(at - run)..<at].firstIndex { [.letter, .digit].contains($0.kind) }
    }

    /// Where the longest domain after the at sign ends: past its last label that can end one.
    private static func domainEnd(after at: Int, in characters: [Character]) -> Int? {
        var start = at + 1, labels = 0, end: Int?
        while true {
            let label = characters[start...].prefix { [.letter, .digit, .joiner].contains($0.kind) }
            if label.isEmpty { return end }
            labels += 1
            if labels > 1, label.count > 1, label.first?.kind == .letter { end = label.endIndex }
            guard label.endIndex < characters.count, characters[label.endIndex].kind == .dot else { return end }
            start = label.endIndex + 1
        }
    }

    // MARK: - The characters of an answer

    /// What a character can be in an address: `joiner` is a hyphen or an underscore, which a name and a domain hold,
    /// `mark` is what only a name holds, and `other` is in neither.
    private enum Kind { case at, dot, letter, digit, joiner, mark, other }

    /// One character, and the byte its spelling starts at.
    private struct Character {
        let kind: Kind
        let start: Int
    }

    private static func characters(of bytes: [UInt8]) -> [Character] {
        var characters: [Character] = [], start = 0
        characters.reserveCapacity(bytes.count)
        while start < bytes.count {
            let (kind, length) = character(at: start, in: bytes)
            characters.append(Character(kind: kind, start: start))
            start += length
        }
        return characters
    }

    private static func character(at start: Int, in bytes: [UInt8]) -> (kind: Kind, length: Int) {
        /// The number that `count` hex digits spell from this byte of the character on.
        func hex(from offset: Int, _ count: Int) -> UInt32? {
            guard start + offset + count <= bytes.count else { return nil }
            var number: UInt32 = 0
            for byte in bytes[(start + offset)..<(start + offset + count)] {
                guard let digit = Swift.Character(Unicode.Scalar(byte)).hexDigitValue else { return nil }
                number = number * 16 + UInt32(digit)
            }
            return number
        }
        switch bytes[start] {
        case UInt8(ascii: "\\"):
            if start + 1 < bytes.count, bytes[start + 1] == UInt8(ascii: "u"), let number = hex(from: 2, 4) { return (kind(number), 6) }
            // Any other escape is a character that no address holds: a line's end, a quote, a slash or the backslash itself.
            return (.other, min(2, bytes.count - start))
        case UInt8(ascii: "%"):
            // A byte of a longer character is no character of its own. It counts as a letter, as most such characters are.
            return hex(from: 1, 2).map { ($0 < 0x80 ? kind($0) : .letter, 3) } ?? (.mark, 1)
        case let byte where byte < 0x80:
            return (kind(UInt32(byte)), 1)
        case let byte:
            let length = byte >= 0xF0 ? 4 : byte >= 0xE0 ? 3 : 2
            let spelled = String(bytes: bytes[start..<min(start + length, bytes.count)], encoding: .utf8)
            // A byte that is not UTF-8 is a letter of an older encoding, as far as an answer can say.
            return spelled?.unicodeScalars.first.map { (kind($0.value), length) } ?? (.letter, 1)
        }
    }

    private static func kind(_ number: UInt32) -> Kind {
        // Half of a character that JSON spells as two escapes counts as a letter, so the halves stay together.
        guard let scalar = Unicode.Scalar(number) else { return .letter }
        switch scalar {
        case "@": return .at
        case ".": return .dot
        case "-", "_": return .joiner
        case "+", "%", "'", "!", "$", "*", "^", "~", "`": return .mark
        case "0"..."9": return .digit
        case "a"..."z", "A"..."Z": return .letter
        case _ where scalar.isASCII: return .other
        default:
            return switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .nonspacingMark, .spacingMark, .decimalNumber: .letter
            default: .other
            }
        }
    }
}

nonisolated extension Recorder {
    /// Keeps an answer with no email address in it, once for each distinct content, and says the hash it is kept under:
    /// the SHA-256 of what is kept, in hex.
    static func keep(_ answer: Data, _ db: Database) throws -> String {
        try keep(cleaned: EmailAddress.removed(from: answer), db)
    }

    /// The same for an answer that has no address left in it.
    static func keep(cleaned bytes: Data, _ db: Database) throws -> String {
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        try db.execute(sql: "INSERT INTO answer (hash, bytes) VALUES (?, ?) ON CONFLICT DO NOTHING", arguments: [hash, bytes])
        return hash
    }
}
