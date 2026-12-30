import CryptoKit
import Foundation
internal import GRDB

/// An email address inside a provider's answer, which the store does not keep.
///
/// An address is an at sign with a name before it and a domain after it. The name is the run of letters, digits and
/// `. _ - + % ' ! $ * ^ ~` and the backtick that ends at the at sign, from its first letter or digit. The domain is two
/// labels or more with a dot between them, the last of two characters or more that start with a letter. Letters are those
/// of any script. So `person@localhost` and `swift@6.4.4` are none, and a picture named `logo@2x.png` is taken for one,
/// because nothing in its shape says otherwise. A name ends at `/ = ? & # { } |` too, which an address may hold and
/// almost none does, because a link writes them before one: `?email=person@example.com`.
///
/// Every character is read as itself, as JSON may spell it, `\u0040`, and as a link may, `%40`. So an address is found in
/// each spelling, and what is cut out never starts or ends inside an escape: a JSON answer stays JSON, though a letter
/// of an escape, as the `n` of `\n`, stands right before the address. An address that a page writes in HTML's character
/// references, or hides from machines in another way, is not found.
///
/// The address is replaced by `[email removed]`, the same for every address, so two answers that differ only in the
/// address become one. It holds nothing that JSON escapes and is no address itself. Every other byte stays.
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
        let bytes = EmailAddress.removed(from: answer)
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        try db.execute(sql: "INSERT INTO answer (hash, bytes) VALUES (?, ?) ON CONFLICT DO NOTHING", arguments: [hash, bytes])
        return hash
    }

    /// Takes the addresses out of the answers that a version before 1.25.0 kept, all or none. Each asking points at its
    /// answer under the new hash.
    ///
    /// The index names the answers that hold an at sign, and SQLite keeps it at every write, an older version's too. So
    /// the first opening reads every answer, and each one after it reads only those few. The index is no migration,
    /// because the store has to open when there is no room to write one, and nothing but the time rests on it: where the
    /// index is absent or was made for other spellings, SQLite reads every answer.
    static func forgetAddressesInAnswers(_ db: Database) throws {
        let holdsAtSign = EmailAddress.atSigns
            .map { "instr(bytes, x'\($0.utf8.map { String(format: "%02x", $0) }.joined())') > 0" }.joined(separator: " OR ")
        try db.execute(sql: "CREATE INDEX IF NOT EXISTS answerWithAtSign ON answer (hash) WHERE \(holdsAtSign)")
        try db.inTransaction {
            for hash in try String.fetchAll(db, sql: "SELECT hash FROM answer WHERE \(holdsAtSign)") {
                guard let bytes = try Data.fetchOne(db, sql: "SELECT bytes FROM answer WHERE hash = ?", arguments: [hash]) else { continue }
                let cleaned = EmailAddress.removed(from: bytes)
                guard cleaned != bytes else { continue }
                try db.execute(sql: "UPDATE asking SET answer = ? WHERE answer = ?", arguments: [try keep(cleaned, db), hash])
                try db.execute(sql: "DELETE FROM answer WHERE hash = ?", arguments: [hash])
            }
            return .commit
        }
    }
}
