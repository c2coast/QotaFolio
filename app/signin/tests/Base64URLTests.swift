import Foundation
@testable import QotaFolioKit
import Testing

/// Base64 as RFC 4648's section 5 writes it, in both directions. The pairs are that document's own of its section 10, with
/// their `=` left off, and bytes worked by hand whose text is made of the two letters that differ from plain Base64's.
@Suite("Base64URL")
struct Base64URLTests {
    static let pairs: [([UInt8], String)] = [
        ([], ""), (Array("f".utf8), "Zg"), (Array("fo".utf8), "Zm8"), (Array("foo".utf8), "Zm9v"), (Array("foob".utf8), "Zm9vYg"),
        // Six bits of 62 four times, then six bits of 63: 111110 is `-` and 111111 is `_`.
        ([0xFB, 0xEF, 0xBE], "----"), ([0xFF, 0xFF, 0xFF], "____"), ([0xFB, 0xFF], "-_8"), ([0xFF], "_w"), ([0x00], "AA"),
    ]

    @Test("Bytes and their text, with - and _ and no = at the end, each give the other", arguments: pairs)
    func bothWays(_ bytes: [UInt8], _ text: String) {
        #expect(Base64URL.encode(Data(bytes)) == text)
        #expect(Base64URL.decode(text) == Data(bytes))
    }

    @Test("A text that spells no bytes gives none", arguments: ["A", "Zm9vY", "Zm9*", "Zm 9v"])
    func notBase64(_ text: String) {
        #expect(Base64URL.decode(text) == nil)
    }
}
