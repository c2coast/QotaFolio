import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The email addresses in the providers' answers. Each hash is the SHA-256 that `shasum -a 256` gives for the answer beside it.
@Suite("The store keeps no email address in an answer")
struct AnswerAddressTests {
    let work = AccountID("00000000-0000-4000-8000-00000000000A")
    let t = Date(timeIntervalSince1970: 1_764_000_000)

    struct Kept: Hashable {
        let hash: String, text: String
    }
    static let person = Kept(hash: "2dd1483c3adc334e3aec619f86cf7457323c3fe500228944a8edd865d0b98bcc", text: #"{"plan":"max","email":"person@example.com"}"#)
    static let other = Kept(hash: "5b2c45869ffbbde3153c5f72d6560598f30dfd7ae51fe63f207d4ee7d16bf289", text: #"{"plan":"max","email":"other@example.com"}"#)
    /// What `person` and `other` both become.
    static let one = Kept(hash: "1a7c65ae135be958c528f70a4c0d232c14f67b51d8160362661a4168cc8cce4e", text: #"{"plan":"max","email":"[email removed]"}"#)
    static let none = Kept(hash: "890aaea0ff21698c9e9e86d2f2290083d79d9f5b0087f99f807d3498d68147c3", text: #"{"plan":"max","seven_day":{"utilization":41}}"#)

    static func kept(_ db: Database) throws -> Set<Kept> {
        Set(try Row.fetchAll(db, sql: "SELECT hash, CAST(bytes AS TEXT) AS text FROM answer").map { Kept(hash: $0["hash"], text: $0["text"]) })
    }

    /// Each asking's answer, by the asking's id.
    static func pointers(_ db: Database) throws -> [String?] {
        try Row.fetchAll(db, sql: "SELECT answer FROM asking ORDER BY id").map { $0["answer"] }
    }

    @Test("An answer is kept with no address in it, and one that holds none is kept byte for byte under the hash it always had")
    func atTheDoor() async throws {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        for (seconds, answer) in [Self.person, Self.other, Self.none].enumerated() {
            try await recorder.record(Asking(account: work, at: t + Double(seconds), trigger: .manual, took: .zero, outcome: .noReading(.unavailable)),
                                      answer: Data(answer.text.utf8))
        }
        #expect(try await recorder.db.read(Self.kept) == [Self.one, Self.none])
        #expect(try await recorder.db.read(Self.pointers) == [Self.one.hash, Self.one.hash, Self.none.hash])
        #expect(try !AddressTests.holdsAddress(file, "@example.com"))
        try recorder.close()
    }

    @Test("A failure's page loses the address in it and is otherwise kept")
    func aFailuresPage() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let failed = Asking(account: work, at: t, trigger: .manual, took: .zero, outcome: .noReading(.unavailable))
        try await recorder.record(failed, answer: Data("<html>\n<p class=\"who\">Signed in as person@example.com</p>\n<img src=\"/a.png\"></html>\n".utf8))
        let kept = try #require(try await recorder.answered().first)
        #expect(kept.asking == failed)
        #expect(String(decoding: kept.answer, as: UTF8.self)
            == "<html>\n<p class=\"who\">Signed in as [email removed]</p>\n<img src=\"/a.png\"></html>\n")
        try recorder.close()
    }
}
