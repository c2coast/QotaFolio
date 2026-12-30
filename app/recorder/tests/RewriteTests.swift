import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// When the store is written anew whole: at the first opening by version 1.25.0 or a later one, because an earlier version
/// left what it deleted in the file, after each cleaning that took an address out, and after each removal. An opening that cannot do it, because
/// another program is reading the store or the disk has no room, leaves it to the next one. `user_version` is 1 once it is
/// done. The stores are written by hand.
@Suite("The store is written anew")
struct RewriteTests {
    /// A store as a version before 1.25.0 leaves it: asking, reading and answer `n` belong together, for each `n` up to
    /// `count` but the first third. Those were of an account that the version removed.
    func earlier(count: Int) async throws -> URL {
        let file = try LegacyFolder().store
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool)
        try await pool.write { db in
            try db.execute(sql: """
                CREATE TEMP TABLE each AS WITH RECURSIVE each (n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM each WHERE n < \(count)) SELECT n FROM each;
                INSERT INTO reading (id, account, at, recordedAt, source, content) SELECT n, 'account', n, n, 'poll', 'reading ' || n FROM each;
                INSERT INTO answer (hash, bytes) SELECT n, CAST(printf('%02000d', n) AS BLOB) FROM each;
                INSERT INTO asking (id, account, at, trigger, tookMilliseconds, reading, answer) SELECT n, 'account', n, 'scheduled', 0, n, n FROM each;
                DELETE FROM asking WHERE id <= \(count / 3);
                DELETE FROM reading WHERE id <= \(count / 3);
                DELETE FROM answer WHERE CAST(hash AS INTEGER) <= \(count / 3);
                """)
        }
        try pool.close()
        return file
    }

    struct Found: Equatable {
        var mark = 0, freePages = 0
        /// The askings that have their own reading and their own answer, each byte as it was written.
        var whole = 0
        var integrity = ""
    }

    static func found(_ db: Database) throws -> Found {
        Found(mark: try Int.fetchOne(db, sql: "PRAGMA user_version") ?? -1, freePages: try Int.fetchOne(db, sql: "PRAGMA freelist_count") ?? -1,
              whole: try Int.fetchOne(db, sql: """
                SELECT count(*) FROM asking JOIN reading ON reading.id = asking.reading JOIN answer ON answer.hash = asking.answer
                WHERE reading.id = asking.id AND reading.content = 'reading ' || asking.id AND asking.at = asking.id
                  AND answer.hash = CAST(asking.id AS TEXT) AND answer.bytes = CAST(printf('%02000d', asking.id) AS BLOB)
                """) ?? -1,
              integrity: try String.fetchOne(db, sql: "PRAGMA integrity_check") ?? "")
    }

    /// The reader is a program in the middle of a read, as `qota` is for a moment. The first recorder is not closed, as after
    /// a crash. The opening takes some 20 ms, and its limit leaves room for a busy Mac.
    @Test("While another program reads the store it opens at once and is not written anew, the next opening does it, and the one after does not")
    func whileAnotherProgramReads() async throws {
        let file = try await earlier(count: 300)
        let pool = try DatabasePool(path: file.path)
        try await pool.write { try $0.execute(sql: "INSERT INTO answer (hash, bytes) VALUES ('address', CAST('from person@example.com' AS BLOB))") }
        #expect(try await pool.read(Self.found).freePages > 1)
        try pool.close()
        var configuration = Configuration()
        configuration.allowsUnsafeTransactions = true
        let reader = try DatabaseQueue(path: file.path, configuration: configuration)
        try await reader.writeWithoutTransaction { db in
            try db.execute(sql: "BEGIN")
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM answer") == 201)
        }

        let start = ContinuousClock.now
        let first = try Recorder(file: file)
        #expect(start.duration(to: .now) < .seconds(5))
        #expect(first.addressesLeft != nil)
        let unwritten = try await first.db.read(Self.found)
        #expect(unwritten.mark == 0 && unwritten.whole == 200)
        #expect(unwritten.freePages > 0)
        #expect(try await first.db.read { try String.fetchAll($0, sql: "SELECT CAST(bytes AS TEXT) FROM answer WHERE bytes LIKE 'from%'") }
            == ["from [email removed]"])
        try await reader.writeWithoutTransaction { try $0.execute(sql: "COMMIT") }

        // The reader's connection stays open and does not read, as a program's does all day.
        let second = try Recorder(file: file)
        #expect(second.addressesLeft == nil)
        #expect(try await second.db.read(Self.found) == Found(mark: 1, freePages: 0, whole: 200, integrity: "ok"))
        #expect(try !AddressTests.holdsAddress(file))
        try await second.db.write { try $0.execute(sql: "DELETE FROM asking; DELETE FROM answer") }
        let freed = try await second.db.read(Self.found).freePages

        let third = try Recorder(file: file)
        #expect(third.addressesLeft == nil)
        #expect(try await third.db.read(Self.found).freePages == freed && freed != 0)
        for recorder in [third, second, first] { try recorder.close() }
        try reader.close()
    }

    /// The older version writes: `count` short answers, each with an address of its own and one asking. The sizes
    /// and the hashes are drawn from the seed.
    static func write(_ name: String, count: Int, seed: UInt64, into file: URL) throws {
        let drawn = Seeded(seed)
        let pool = try DatabasePool(path: file.path)
        try pool.write { db in
            for n in 0..<count {
                let start = #"{"email":"\#(name)\#(n)@example.com","more":""#
                let answer = Data((start + String(repeating: "x", count: drawn.int(in: 200...600) - start.count) + #""}"#).utf8)
                let hash = (0..<4).map { _ in String(format: "%016lx", drawn.next()) }.joined()
                try db.execute(sql: "INSERT INTO answer (hash, bytes) VALUES (?, ?)", arguments: [hash, answer])
                try db.execute(sql: "INSERT INTO asking (account, at, trigger, tookMilliseconds, reason, answer) VALUES ('account', ?, 'manual', 0, 'unavailable', ?)",
                               arguments: [n, hash])
            }
        }
        try pool.close()
    }

    /// When SQLite moves rows from one page to another it can leave an old copy of one in the unused part of a page, where
    /// `secure_delete` does not reach and no free page tells of it. Whether it does rests on the rows' sizes and hashes, so
    /// the stores are many, and both are drawn from fixed seeds. When only free pages called for a rewrite, once, an
    /// address stayed in 2 of these 50 stores at the first opening, and in 6 after the older version had written again.
    @Test("No address can be read in a small store's files after its first opening, nor after an older version wrote more and this one opened it again")
    func anOldCopyOfARow() async throws {
        let empty = try LegacyFolder().store
        let pool = try DatabasePool(path: empty.path)
        try Recorder.schema.migrate(pool)
        try pool.close()
        var first = 0, back = 0
        for store in 35..<85 {
            let file = try LegacyFolder().store
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            try FileManager.default.copyItem(at: empty, to: file)
            try Self.write("first", count: 14, seed: UInt64(store), into: file)
            try Recorder(file: file).close()
            if try AddressTests.holdsAddress(file, "@example.com") { first += 1 }

            try Self.write("back", count: 40, seed: UInt64(1000 + store), into: file)
            let recorder = try Recorder(file: file)
            #expect(try await recorder.db.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM asking JOIN answer ON hash = answer") } == 54)
            try recorder.close()
            if try AddressTests.holdsAddress(file, "@example.com") { back += 1 }
        }
        #expect((first, back) == (0, 0), "the stores of 50 that hold an address after each opening")
    }

    /// Which account each asking is of and how long its answer is are drawn from fixed seeds, as above. When a removal called
    /// for no rewrite, the id stayed in 12 of these 20 stores.
    @Test("No byte of a removed account's id can be read in a small store's files after the opening that comes after its removal")
    func anOldCopyOfARemovedAccount() async throws {
        let empty = try LegacyFolder().store
        let made = try Recorder(file: empty)
        let accounts = [RemovalStoreTests.work, RemovalStoreTests.home].enumerated().map { place, account in
            var account = account
            account.order = place
            return account
        }
        try await made.setAccounts(accounts)
        try made.close()
        let (gone, stays) = (accounts[0], accounts[1])
        var left = 0
        for store in 0..<20 {
            let file = try LegacyFolder().store, drawn = Seeded(UInt64(store))
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            try FileManager.default.copyItem(at: empty, to: file)
            let recorder = try Recorder(file: file)
            #expect(try await recorder.db.read(Self.found).mark == 1)
            for minutes in 0..<400 {
                let account = drawn.int(in: 0...2) == 0 ? stays : gone
                let answer = Data(String(repeating: "x", count: drawn.int(in: 1...600)).utf8)
                try await recorder.record(RemovalStoreTests.read(account, at: Double(minutes)), answer: answer)
            }
            let kept = try await recorder.askings(of: stays.id)
            var home = stays
            home.order = 0
            try await recorder.setAccounts([home])
            try await recorder.forget(gone.id)
            try await recorder.finishRemoval(of: gone.id)
            try recorder.close()

            let next = try Recorder(file: file)
            #expect(next.addressesLeft == nil)
            #expect(try await next.db.read(Self.found).mark == 1)
            #expect(try await next.askings(of: stays.id) == kept)
            try next.close()
            if try AddressTests.holdsAddress(file, gone.id.rawValue) { left += 1 }
        }
        #expect(left == 0, "the stores of 20 that hold the id")
    }

    /// The note of a removal that waits for a folder is cleared after the opening that wrote the store anew, and an account
    /// that was never read has no history to delete.
    @Test("The delete of a history and the clearing of a note each call for a rewrite, and one that takes nothing out does not")
    func whatCallsForARewrite() async throws {
        let file = try LegacyFolder().store
        let work = RemovalStoreTests.work.id
        func opened(_ step: (Recorder) async throws -> Void) async throws -> Int {
            let recorder = try Recorder(file: file)
            #expect(try await recorder.db.read(Self.found).mark == 1)
            try await step(recorder)
            let mark = try await recorder.db.read(Self.found).mark
            try recorder.close()
            return mark
        }
        #expect(try await opened { recorder in
            try await recorder.setAccounts([RemovalStoreTests.work])
            try await recorder.record(RemovalStoreTests.failed(RemovalStoreTests.work, at: 0), answer: nil)
            try await recorder.setAccounts([])
        } == 1)
        #expect(try await opened { try await $0.forget(work) } == 0)
        #expect(try await opened { try await $0.forget(work) } == 1)
        #expect(try await opened { try await $0.finishRemoval(of: work) } == 0)
        #expect(try await opened { try await $0.finishRemoval(of: work) } == 1)
    }

    /// The reader is in the way of the rewrite and not of the cleaning, as a quit or a crash between the two is.
    @Test("An opening that takes an address out of a store already written anew takes the mark back, so the next opening writes it anew if this one could not",
          arguments: ["an account's", "an answer's"])
    func theMarkIsTakenBack(address: String) async throws {
        let file = try LegacyFolder().store
        try Recorder(file: file).close()
        let pool = try DatabasePool(path: file.path)
        #expect(try await pool.read(Self.found).mark == 1)
        try await pool.write { db in
            try db.execute(sql: address == "an account's"
                ? "INSERT INTO account VALUES ('account', 'anthropic', 'Work', 0, 'connected', NULL, 'key', NULL, 'person@example.com')"
                : "INSERT INTO answer (hash, bytes) VALUES ('address', CAST('from person@example.com' AS BLOB))")
        }
        try pool.close()
        var configuration = Configuration()
        configuration.allowsUnsafeTransactions = true
        let reader = try DatabaseQueue(path: file.path, configuration: configuration)
        try await reader.writeWithoutTransaction { db in
            try db.execute(sql: "BEGIN")
            #expect(try Int.fetchOne(db, sql: "PRAGMA user_version") == 1)
        }

        let first = try Recorder(file: file)
        #expect(first.addressesLeft != nil)
        #expect(try await first.db.read(Self.found).mark == 0)
        try await reader.writeWithoutTransaction { try $0.execute(sql: "COMMIT") }

        let second = try Recorder(file: file)
        #expect(second.addressesLeft == nil)
        #expect(try await second.db.read(Self.found).mark == 1)
        #expect(try !AddressTests.holdsAddress(file))
        for recorder in [second, first] { try recorder.close() }
        try reader.close()
    }

    private final class Here {}

    /// The process is `tools/migrate`, which opens a store as the app does. SQLite writes the new store into the log first, so
    /// the test kills the process once the log has a twelfth of the old store's size. On a busy Mac the rewrite can be over
    /// before the kill reaches the process. The store then has no free page, and the test starts again with a fresh copy.
    @Test("A process that dies while it writes the store anew leaves it whole, and the next opening does it")
    func diesInTheMiddle() async throws {
        let written = try await earlier(count: 30_000)
        var folders = [written.deletingLastPathComponent()]
        defer { folders.forEach { try? FileManager.default.removeItem(at: $0) } }
        func size(_ path: String) -> Int { (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0 }
        let enough = size(written.path) / 12
        var file = written, left = Found(), log = 0
        for _ in 0..<20 where left.freePages == 0 {
            file = try LegacyFolder().store
            folders.append(file.deletingLastPathComponent())
            try FileManager.default.copyItem(at: written, to: file)
            let child = Process()
            child.executableURL = Bundle(for: Here.self).bundleURL.deletingLastPathComponent().appending(path: "migrate")
            child.arguments = ["--from", file.deletingLastPathComponent().appending(path: "none").path, "--into", file.path]
            child.environment = [:]
            child.standardOutput = FileHandle.nullDevice
            try child.run()
            while child.isRunning, size(file.path + "-wal") < enough { usleep(200) }
            kill(child.processIdentifier, SIGKILL)
            child.waitUntilExit()
            log = size(file.path + "-wal")
            let pool = try DatabasePool(path: file.path)
            left = try await pool.read(Self.found)
            try pool.close()
        }
        #expect(left.freePages > 1 && log >= enough)
        #expect(left == Found(mark: 0, freePages: left.freePages, whole: 20_000, integrity: "ok"))

        let next = try Recorder(file: file)
        #expect(next.addressesLeft == nil)
        #expect(try await next.db.read(Self.found) == Found(mark: 1, freePages: 0, whole: 20_000, integrity: "ok"))
        try next.close()
    }

    /// A store that has nothing to take out does not ask for room.
    @Test("On a disk that the cleaning and the rewrite could fill neither starts, the store opens as it was, and an opening with room does both")
    func aDiskAlmostFull() async throws {
        let file = try await earlier(count: 300)
        let pool = try DatabasePool(path: file.path)
        try await pool.write { try $0.execute(sql: "INSERT INTO answer (hash, bytes) VALUES ('address', CAST('from person@example.com' AS BLOB))") }
        try pool.close()
        let before = try Self.size(file)

        let first = try Recorder(file: file) { _ in 2 * before + 99_999_999 }
        #expect(first.addressesLeft != nil)
        #expect(try Self.size(file) == before)
        let untouched = try await first.db.read(Self.found)
        #expect(untouched == Found(mark: 0, freePages: untouched.freePages, whole: 200, integrity: "ok") && untouched.freePages > 1)
        #expect(try AddressTests.holdsAddress(file))
        try first.close()

        let second = try Recorder(file: file) { _ in 2 * before + 100_000_000 }
        #expect(second.addressesLeft == nil)
        #expect(try await second.db.read(Self.found) == Found(mark: 1, freePages: 0, whole: 200, integrity: "ok"))
        #expect(try !AddressTests.holdsAddress(file))
        try second.close()
        let third = try Recorder(file: file) { _ in 0 }
        #expect(third.addressesLeft == nil)
        try third.close()
    }

    /// The bytes that a store takes on the disk, its log with it.
    static func size(_ file: URL) throws -> Int {
        try ["", "-wal"].reduce(0) { sum, side in
            let path = file.path + side
            return try sum + (FileManager.default.fileExists(atPath: path) ? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int ?? 0 : 0)
        }
    }

    enum Step: String, CaseIterable, Codable { case cleaning, rewrite }

    /// Another program fills the disk once the opening has looked at its room. In place of a full disk, a process of its own
    /// may from then on write no file past a size. The cleaning writes each answer anew and stops at a tenth of the store's
    /// size. The rewrite puts the whole store into the log, which is a little longer than the store because it numbers each
    /// page, so it stops near the log's end. The process ends without closing the store, as the app does.
    @Test("A cleaning or a rewrite that finds no room leaves the store no larger than it was, and the next opening finishes it with every row", arguments: Step.allCases)
    func noRoom(step: Step) async throws {
        let count = step == .cleaning ? 1500 : 6000
        let file = try await earlier(count: count)
        let pool = try DatabasePool(path: file.path)
        if step == .cleaning {
            try await pool.write { try $0.execute(sql: "UPDATE answer SET bytes = CAST('person@example.com ' || CAST(bytes AS TEXT) AS BLOB)") }
        }
        try await pool.vacuum()
        try await pool.write { try $0.execute(sql: "DELETE FROM asking WHERE id > \(count - 10); DELETE FROM answer WHERE CAST(hash AS INTEGER) > \(count - 10)") }
        try pool.close()
        let path = file.path, before = try Self.size(file), limit = step == .cleaning ? before / 10 : before

        await #expect(processExitsWith: .success) { [path = path as String, before = before as Int, limit = limit as Int, step = step as Step] in
            let file = URL(fileURLWithPath: path)
            let recorder = try Recorder(file: file) { _ in
                signal(SIGXFSZ, SIG_IGN)
                var largest = rlimit()
                getrlimit(RLIMIT_FSIZE, &largest)
                largest.rlim_cur = rlim_t(limit)
                #expect(setrlimit(RLIMIT_FSIZE, &largest) == 0)
                return .max
            }
            #expect("\(recorder.addressesLeft as Any)".contains("disk I/O error"))
            #expect(try RewriteTests.size(file) <= before, "the log keeps what it grew to")
            #expect(try await recorder.db.read(RewriteTests.found).mark == 0)
            #expect(try AddressTests.holdsAddress(file) == (step == .cleaning))
        }

        let next = try Recorder(file: file)
        #expect(next.addressesLeft == nil)
        #expect(try !AddressTests.holdsAddress(file))
        let found = try await next.db.read { db in
            try (Self.found(db), Int.fetchOne(db, sql: """
                SELECT count(*) FROM asking JOIN reading ON reading.id = asking.reading JOIN answer ON answer.hash = asking.answer
                WHERE answer.bytes = CAST('[email removed] ' || printf('%02000d', asking.id) AS BLOB)
                """))
        }
        #expect(found.0 == Found(mark: 1, freePages: 0, whole: step == .cleaning ? 0 : 3990, integrity: "ok"))
        #expect(found.1 == (step == .cleaning ? 990 : 0))
        try next.close()
    }
}
