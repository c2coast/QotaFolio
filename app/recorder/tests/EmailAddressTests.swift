import Foundation
@testable import Store
import Testing

/// What is taken out of a provider's answer and what stays. Each answer is written by hand, as it came and as it is kept.
@Suite("An email address in an answer")
struct EmailAddressTests {
    static let held: [(sent: String, kept: String)] = [
        // JSON: in a field, in a key, twice in one text, and beside each escape that could be cut in two.
        (#"{"email":"person@example.com"}"#, #"{"email":"[email removed]"}"#),
        (#"{"seats":{"first.last+tag@mail.example.co.uk":1.50}}"#, #"{"seats":{"[email removed]":1.50}}"#),
        (#"{"to":"a@example.com, b@example.com"}"#, #"{"to":"[email removed], [email removed]"}"#),
        (#"{"note":"Sent to:\nperson@example.com\tnow"}"#, #"{"note":"Sent to:\n[email removed]\tnow"}"#),
        (#"{"note":"C:\\person@example.com\\x"}"#, #"{"note":"C:\\[email removed]\\x"}"#),
        (#"{"raw":"{\"email\":\"person@example.com\"}"}"#, #"{"raw":"{\"email\":\"[email removed]\"}"}"#),
        (#"{"email":"person\u0040example.com"}"#, #"{"email":"[email removed]"}"#),
        (#"{"email":"jos\u00e9.o\u0027brien\u002btag@example.com"}"#, #"{"email":"[email removed]"}"#),
        (#"{"note":"\u003cperson@example.com\u003e"}"#, #"{"note":"\u003c[email removed]\u003e"}"#),
        (#"{"email":"\ud840\udc0b@example.com"}"#, #"{"email":"[email removed]"}"#),
        // Links, where the name stands behind a mark an address may hold.
        (#"{"url":"https:\/\/example.com\/pay?email=person@example.com&x=1"}"#, #"{"url":"https:\/\/example.com\/pay?email=[email removed]&x=1"}"#),
        (#"{"url":"https://example.com/pay?email=first%2Blast%40example.com%26x"}"#, #"{"url":"https://example.com/pay?email=[email removed]%26x"}"#),
        // A page and a plain text.
        ("<a href='mailto:person@example.com'>person@example.com</a>.", "<a href='mailto:[email removed]'>[email removed]</a>."),
        ("<input value='o'brien@example.com'>", "<input value='[email removed]'>"),
        ("Write to person@example.com. Or “josé@exämple.com”", "Write to [email removed]. Or “[email removed]”"),
        ("person@example.com.1 a@b@example.com", "[email removed].1 a@[email removed]"),
        ("logo@2x.png", "[email removed]"),
    ]

    @Test("An address is replaced wherever it stands and however it is spelled, and everything beside it stays", arguments: held)
    func removed(sent: String, kept: String) throws {
        let answer = EmailAddress.removed(from: Data(sent.utf8))
        #expect(String(decoding: answer, as: UTF8.self) == kept)
        #expect(EmailAddress.removed(from: answer) == answer, "what is kept is kept as it is")
        if sent.hasPrefix("{") { _ = try JSONSerialization.jsonObject(with: answer) }
    }

    @Test("What is no address stays, byte for byte", arguments: [
        #"{"handle":"@person","ping":"@example.com","npm":"swift@6.4.4","host":"person@localhost"}"#,
        #"{"key":"\u0040","rest":"100%40","end":"\"@\""}"#, "@", "a@", "@.", "a@b.", "a@b.c", "\\", "a@b\\u00", "%4", "",
    ])
    func stays(sent: String) {
        #expect(EmailAddress.removed(from: Data(sent.utf8)) == Data(sent.utf8))
    }

    @Test("An answer that is not UTF-8 loses its address and keeps its other bytes")
    func anotherEncoding() {
        // Latin-1: "é: josé@example.com é".
        let sent = Data([0xE9, 0x3A, 0x20, 0x6A, 0x6F, 0x73, 0xE9]) + Data("@example.com ".utf8) + Data([0xE9])
        #expect(EmailAddress.removed(from: sent) == Data([0xE9, 0x3A, 0x20]) + Data("[email removed] ".utf8) + Data([0xE9]))
    }
}
