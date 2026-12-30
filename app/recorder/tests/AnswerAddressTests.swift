import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The email addresses in the providers' answers that each version before 1.25.0 kept as they came. The stores are written by
/// hand, as those versions wrote them. Each hash is the SHA-256 that `shasum -a 256` gives for the answer beside it.
@Suite("The store keeps no email address in an answer")
struct AnswerAddressTests {
    let work = AccountID("00000000-0000-4000-8000-00000000000A")
    let home = AccountID("00000000-0000-4000-8000-00000000000B")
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

    func reading(_ seconds: TimeInterval) -> SentReading {
        SentReading(account: work, at: t + seconds, limits: [.init(kind: .week, used: 41, resets: nil)])
    }

    /// Five askings as a version before 1.25.0 kept them: `person` answered two of them, `other` one, `none` one, and one
    /// had no answer. The first ended in a reading.
    func write(_ db: Database) throws {
        let id = try Recorder.ingest(reading(0), from: .poll, recordedAt: t, db).id
        for kept in [Self.person, Self.other, Self.none] {
            try db.execute(sql: "INSERT INTO answer (hash, bytes) VALUES (?, ?)", arguments: [kept.hash, Data(kept.text.utf8)])
        }
        try db.execute(sql: """
            INSERT INTO asking (id, account, at, trigger, tookMilliseconds, reading, reason, answer) VALUES
              (1, ?1, 1764000000, 'scheduled', 300, ?3, NULL, ?4),
              (2, ?1, 1764000060, 'manual', 0, NULL, 'unreadableAnswer', ?4),
              (3, ?2, 1764000120, 'scheduled', 0, NULL, 'unreadableAnswer', ?5),
              (4, ?1, 1764000180, 'wake', 0, NULL, 'unavailable', ?6),
              (5, ?1, 1764000240, 'wake', 0, NULL, 'needsSignIn', NULL)
            """, arguments: [work.rawValue, home.rawValue, id, Self.person.hash, Self.other.hash, Self.none.hash])
    }

    var askings: [Asking] {
        [Asking(account: work, at: t, trigger: .scheduled, took: .milliseconds(300), outcome: .reading(reading(0))),
         Asking(account: work, at: t + 60, trigger: .manual, took: .zero, outcome: .noReading(.unreadableAnswer)),
         Asking(account: work, at: t + 180, trigger: .wake, took: .zero, outcome: .noReading(.unavailable)),
         Asking(account: work, at: t + 240, trigger: .wake, took: .zero, outcome: .noReading(.needsSignIn))]
    }

    /// A store of the version before, in a file that no recorder of this version has opened.
    func earlier() async throws -> URL {
        let file = try LegacyFolder().store
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool)
        try await pool.write(write)
        try pool.close()
        return file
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

    @Test("A store of the version before holds no address once this one has opened it, two answers that differed only in the address are one, and every asking has its answer")
    func opened() async throws {
        let file = try await earlier()
        #expect(try AddressTests.holdsAddress(file, "@example.com"))

        let recorder = try Recorder(file: file)
        #expect(try !AddressTests.holdsAddress(file, "@example.com"), "an address is in the file or its log")
        #expect(recorder.addressesLeft == nil)
        #expect(try await recorder.db.read(Self.kept) == [Self.one, Self.none])
        #expect(try await recorder.db.read(Self.pointers) == [Self.one.hash, Self.one.hash, Self.one.hash, Self.none.hash, nil])
        #expect(try await recorder.askings(of: work) == askings)
        #expect(try await recorder.readings() == [[reading(0)]])
        try recorder.close()
    }

    /// As its answers are deleted, SQLite moves those still there out of pages that are nearly empty, and writes nothing over
    /// the pages it then sets free. The account's two answers here leave one such page, and the 302 leave more. No recorder
    /// of this version has opened the store, and the older one did not close it, as after a quit.
    @Test("The answers of an account that an earlier version removed are gone from the store's files too", arguments: [0, 300])
    func ofARemovedAccount(more: Int) async throws {
        let file = try LegacyFolder().store
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool)
        try await pool.write { db in
            func keep(_ hash: String, _ text: String, bytes: Int) throws {
                let answer = Data((text + String(repeating: "x", count: bytes - text.count)).utf8)
                try db.execute(sql: "INSERT INTO answer (hash, bytes) VALUES (?, ?)", arguments: [hash, answer])
            }
            try keep("first", "", bytes: 1200)
            try keep("second", "", bytes: 3000)
            try keep("removed-a", "a@example.com", bytes: 2000)
            try keep("removed-b", "b@example.com", bytes: 600)
            for n in 0..<more { try keep("removed-\(n)", "person\(n)@example.com", bytes: 1000 + n) }
            try db.execute(sql: "DELETE FROM answer WHERE hash LIKE 'removed-%'")
            #expect(try (Int.fetchOne(db, sql: "PRAGMA freelist_count") == 1) == (more == 0))
        }
        try await pool.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
        try await pool.write { try $0.execute(sql: "UPDATE store SET heldAccounts = 1") }
        #expect(try AddressTests.holdsAddress(file, "@example.com"))

        let recorder = try Recorder(file: file)
        #expect(recorder.addressesLeft == nil)
        #expect(try !AddressTests.holdsAddress(file, "@example.com"))
        #expect(try await recorder.db.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM answer") } == 2)
        try recorder.close()
        try pool.close()
    }

    /// The answers hold no address, so nothing but the delete itself takes them out of the file, and the pages it leaves free
    /// show that no opening wrote the store anew. The first recorder is not closed, as after a quit.
    @Test("The answers of an account that this version removes are gone from the store's files, which are not written anew")
    func ofAnAccountRemovedHere() async throws {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        for n in 0..<300 {
            let (account, words) = n % 2 == 0 ? (work, "the answer of Work") : (home, "the answer of Home")
            try await recorder.record(Asking(account: account, at: t + Double(n), trigger: .scheduled, took: .zero, outcome: .noReading(.unavailable)),
                                      answer: Data("\(words), number \(n)\(String(repeating: ".", count: 600 + 7 * n))".utf8))
        }
        #expect(try AddressTests.holdsAddress(file, "the answer of Work"))
        try await recorder.forget(work)

        let next = try Recorder(file: file)
        #expect(try !AddressTests.holdsAddress(file, "the answer of Work"))
        #expect(try AddressTests.holdsAddress(file, "the answer of Home"))
        #expect(try await next.db.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM answer") } == 150)
        #expect(try await next.db.read(Self.freePages) > 1)
        try next.close()
        try recorder.close()
    }

    static func freePages(_ db: Database) throws -> Int { try Int.fetchOne(db, sql: "PRAGMA freelist_count") ?? 0 }

    /// A rewrite leaves no free page, so the count of them says whether there was one.
    @Test("A later opening does not write the store anew, though it has free pages")
    func laterOpening() async throws {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        try await recorder.db.write { db in
            for n in 0..<40 { try db.execute(sql: "INSERT INTO answer (hash, bytes) VALUES (?, zeroblob(2000))", arguments: ["\(n)"]) }
            try db.execute(sql: "DELETE FROM answer")
        }
        let free = try await recorder.db.read(Self.freePages)
        #expect(free > 1)
        try recorder.close()

        let later = try Recorder(file: file)
        #expect(later.addressesLeft == nil)
        #expect(try await later.db.read(Self.freePages) == free)
        try later.close()
    }

    static func schema(_ db: Database) throws -> [String] {
        try String.fetchAll(db, sql: "SELECT concat_ws(' ', type, name, rootpage, sql) FROM sqlite_schema ORDER BY name")
            + [String(Int.fetchOne(db, sql: "PRAGMA schema_version") ?? 0)]
    }

    /// SQLite counts each change of the schema, so a table that is made and dropped shows too. GRDB makes and drops one of
    /// its own when it opens a store with an empty log. The first recorder is not closed, so the log is not empty here.
    @Test("A later opening changes nothing in the store's schema, and no opening leaves a table named cleared")
    func schemaOfALaterOpening() async throws {
        let file = try await earlier()
        let recorder = try Recorder(file: file)
        try await recorder.beat(at: t, gap: 60)
        let before = try await recorder.db.read(Self.schema)
        #expect(!before.contains { $0.hasPrefix("table cleared") })

        let later = try Recorder(file: file)
        #expect(later.addressesLeft == nil)
        #expect(try await later.db.read(Self.schema) == before)
        try later.close()
        try recorder.close()
    }

    /// `qota` or a tool reads the store at the moment the app opens it, so SQLite cannot empty its log. The first recorder is
    /// not closed, as after a crash.
    @Test("An address that stayed because another program was reading the store is gone from its files after the next opening")
    func whileAnotherProgramReads() async throws {
        let file = try await earlier()
        var configuration = Configuration()
        configuration.allowsUnsafeTransactions = true
        let reader = try DatabaseQueue(path: file.path, configuration: configuration)
        try await reader.writeWithoutTransaction { db in
            try db.execute(sql: "BEGIN")
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM answer") == 3)
        }
        let first = try Recorder(file: file)
        #expect(first.addressesLeft != nil)
        #expect(try AddressTests.holdsAddress(file, "@example.com"))
        #expect(try await first.askings(of: work) == askings)
        try await reader.writeWithoutTransaction { try $0.execute(sql: "COMMIT") }

        let second = try Recorder(file: file)
        #expect(second.addressesLeft == nil)
        #expect(try !AddressTests.holdsAddress(file, "@example.com"), "an address is in the file or its log")
        #expect(try await second.db.read(Self.kept) == [Self.one, Self.none])
        try second.close()
        try first.close()
        try reader.close()
    }

    @Test("Version 1.4.0 opens the store and reads its readings and askings, and an address in an answer it keeps is gone when this version opens it again")
    func goingBack() async throws {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        let asking = Asking(account: work, at: t, trigger: .scheduled, took: .milliseconds(300), outcome: .reading(reading(0)))
        try await recorder.record(asking, answer: Data(Self.none.text.utf8))
        try recorder.close()

        let pool = try DatabasePool(path: file.path)
        try AddressTests.old.migrate(pool)
        try await pool.write { db in
            #expect(try AddressTests.old.hasCompletedMigrations(db))
            let read = try Row.fetchAll(db, sql: """
                SELECT asking.at, reading.at AS read, used, answer FROM asking JOIN reading ON reading.id = asking.reading
                JOIN readingLimit ON readingLimit.reading = reading.id
                """)
            #expect(read.map { [$0["at"], $0["read"], $0["used"]] as [Double] } == [[1_764_000_000, 1_764_000_000, 41]])
            #expect(read.map { $0["answer"] as String } == [Self.none.hash])
            // The answer as 1.4.0 keeps it, whole, and the asking it answered.
            try db.execute(sql: "INSERT INTO answer (hash, bytes) VALUES (?, ?) ON CONFLICT DO NOTHING", arguments: [Self.person.hash, Data(Self.person.text.utf8)])
            try db.execute(sql: """
                INSERT INTO asking (account, at, trigger, tookMilliseconds, reading, reason, answer) VALUES (?, 1764000060, 'manual', 0, NULL, 'unavailable', ?)
                """, arguments: [work.rawValue, Self.person.hash])
        }
        try pool.close()
        #expect(try AddressTests.holdsAddress(file))

        let back = try Recorder(file: file)
        #expect(try !AddressTests.holdsAddress(file))
        #expect(try await back.db.read(Self.kept) == [Self.one, Self.none])
        #expect(try await back.db.read(Self.pointers) == [Self.none.hash, Self.one.hash])
        #expect(try await back.askings(of: work)
            == [asking, Asking(account: work, at: t + 60, trigger: .manual, took: .zero, outcome: .noReading(.unavailable))])
        try back.close()
    }
}
