import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// When the store is written anew whole: after each removal, because what is deleted can still be read in the file. An opening
/// that cannot do it, because another program is reading the store or the disk has no room, leaves it to the next one.
/// `user_version` is 1 once it is done. The stores are written by hand.
@Suite("The store is written anew")
struct RewriteTests {
    /// A store whose rewrite is due: asking, reading and answer `n` belong together, for each `n` up to `count` but the first
    /// third. Those were of an account that was removed, and the file still holds them.
    func due(count: Int) async throws -> URL {
        let file = try Stores.new()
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
        let file = try await due(count: 300)
        let pool = try DatabasePool(path: file.path)
        #expect(try await pool.read(Self.found).freePages > 1)
        try pool.close()
        var configuration = Configuration()
        configuration.allowsUnsafeTransactions = true
        let reader = try DatabaseQueue(path: file.path, configuration: configuration)
        try await reader.writeWithoutTransaction { db in
            try db.execute(sql: "BEGIN")
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM answer") == 200)
        }

        let start = ContinuousClock.now
        let first = try Recorder(file: file)
        #expect(start.duration(to: .now) < .seconds(5))
        #expect(first.rewriteFailure != nil)
        let unwritten = try await first.db.read(Self.found)
        #expect(unwritten.mark == 0 && unwritten.whole == 200)
        #expect(unwritten.freePages > 0)
        try await reader.writeWithoutTransaction { try $0.execute(sql: "COMMIT") }

        // The reader's connection stays open and does not read, as a program's does all day.
        let second = try Recorder(file: file)
        #expect(second.rewriteFailure == nil)
        #expect(try await second.db.read(Self.found) == Found(mark: 1, freePages: 0, whole: 200, integrity: "ok"))
        try await second.db.write { try $0.execute(sql: "DELETE FROM asking; DELETE FROM answer") }
        let freed = try await second.db.read(Self.found).freePages

        let third = try Recorder(file: file)
        #expect(third.rewriteFailure == nil)
        #expect(try await third.db.read(Self.found).freePages == freed && freed != 0)
        for recorder in [third, second, first] { try recorder.close() }
        try reader.close()
    }

    /// Which account each asking is of and how long its answer is are drawn from fixed seeds, as above. When a removal called
    /// for no rewrite, the id stayed in 12 of these 20 stores.
    @Test("No byte of a removed account's id can be read in a small store's files after the opening that comes after its removal")
    func anOldCopyOfARemovedAccount() async throws {
        let empty = try Stores.new()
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
            let file = try Stores.new(), drawn = Seeded(UInt64(store))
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
            #expect(next.rewriteFailure == nil)
            #expect(try await next.db.read(Self.found).mark == 1)
            #expect(try await next.askings(of: stays.id) == kept)
            try next.close()
            if try Self.holds(file, gone.id.rawValue) { left += 1 }
        }
        #expect(left == 0, "the stores of 20 that hold the id")
    }

    /// The note of a removal that waits for a folder is cleared after the opening that wrote the store anew, and an account
    /// that was never read has no history to delete.
    @Test("The delete of a history and the clearing of a note each call for a rewrite, and one that takes nothing out does not")
    func whatCallsForARewrite() async throws {
        let file = try Stores.new()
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

    /// SQLite writes the new store into the log first, so the process kills itself once the log has a twelfth of the old store's
    /// size. On a busy Mac the rewrite can be over before that, and then it kills itself at the end: the store has no free page,
    /// and the test starts again with a fresh copy.
    @Test("A process that dies while it writes the store anew leaves it whole, and the next opening does it")
    func diesInTheMiddle() async throws {
        let written = try await due(count: 30_000)
        var folders = [written.deletingLastPathComponent()]
        defer { folders.forEach { try? FileManager.default.removeItem(at: $0) } }
        let enough = Self.length(written.path) / 12
        var file = written, left = Found(), log = 0
        for _ in 0..<20 where left.freePages == 0 {
            file = try Stores.new()
            folders.append(file.deletingLastPathComponent())
            try FileManager.default.copyItem(at: written, to: file)
            await #expect(processExitsWith: .signal(SIGKILL)) { [path = file.path as String, enough = enough as Int] in
                Thread.detachNewThread {
                    while RewriteTests.length(path + "-wal") < enough { usleep(200) }
                    kill(getpid(), SIGKILL)
                }
                _ = try Recorder(file: URL(fileURLWithPath: path))
                kill(getpid(), SIGKILL)
            }
            log = Self.length(file.path + "-wal")
            let pool = try DatabasePool(path: file.path)
            left = try await pool.read(Self.found)
            try pool.close()
        }
        #expect(left.freePages > 1 && log >= enough)
        #expect(left == Found(mark: 0, freePages: left.freePages, whole: 20_000, integrity: "ok"))

        let next = try Recorder(file: file)
        #expect(next.rewriteFailure == nil)
        #expect(try await next.db.read(Self.found) == Found(mark: 1, freePages: 0, whole: 20_000, integrity: "ok"))
        try next.close()
    }

    /// How many bytes a file has, or none when it is not there.
    static func length(_ path: String) -> Int { (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0 }

    /// A store that has nothing to take out does not ask for room.
    @Test("On a disk that the rewrite could fill it does not start, the store opens as it was, and an opening with room does it")
    func aDiskAlmostFull() async throws {
        let file = try await due(count: 300)
        let before = try Self.size(file)

        let first = try Recorder(file: file) { _ in 2 * before + 99_999_999 }
        #expect(first.rewriteFailure != nil)
        #expect(try Self.size(file) == before)
        let untouched = try await first.db.read(Self.found)
        #expect(untouched == Found(mark: 0, freePages: untouched.freePages, whole: 200, integrity: "ok") && untouched.freePages > 1)
        try first.close()

        let second = try Recorder(file: file) { _ in 2 * before + 100_000_000 }
        #expect(second.rewriteFailure == nil)
        #expect(try await second.db.read(Self.found) == Found(mark: 1, freePages: 0, whole: 200, integrity: "ok"))
        try second.close()
        let third = try Recorder(file: file) { _ in 0 }
        #expect(third.rewriteFailure == nil)
        try third.close()
    }

    /// The bytes that a store takes on the disk, its log with it.
    static func size(_ file: URL) throws -> Int {
        try ["", "-wal"].reduce(0) { sum, side in
            let path = file.path + side
            return try sum + (FileManager.default.fileExists(atPath: path) ? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int ?? 0 : 0)
        }
    }

    /// Whether the store, or a file of SQLite's beside it, holds this text.
    static func holds(_ file: URL, _ text: String) throws -> Bool {
        try FileManager.default.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(file.lastPathComponent) }
            .contains { try Data(contentsOf: $0).range(of: Data(text.utf8)) != nil }
    }

    /// Another program fills the disk once the opening has looked at its room. In place of a full disk, a process of its own
    /// may from then on write no file past the store's size. The rewrite puts the whole store into the log, which is a little
    /// longer than the store because it numbers each page, so it stops near the log's end. The process ends without closing
    /// the store, as the app does.
    @Test("A rewrite that finds no room leaves the store no larger than it was, and the next opening finishes it with every row")
    func noRoom() async throws {
        let file = try await due(count: 6000)
        let pool = try DatabasePool(path: file.path)
        try await pool.vacuum()
        try await pool.write { try $0.execute(sql: "DELETE FROM asking WHERE id > 5990; DELETE FROM answer WHERE CAST(hash AS INTEGER) > 5990") }
        try pool.close()
        let path = file.path, before = try Self.size(file)

        await #expect(processExitsWith: .success) { [path = path as String, before = before as Int] in
            let file = URL(fileURLWithPath: path)
            let recorder = try Recorder(file: file) { _ in
                signal(SIGXFSZ, SIG_IGN)
                var largest = rlimit()
                getrlimit(RLIMIT_FSIZE, &largest)
                largest.rlim_cur = rlim_t(before)
                #expect(setrlimit(RLIMIT_FSIZE, &largest) == 0)
                return .max
            }
            #expect("\(recorder.rewriteFailure as Any)".contains("disk I/O error"))
            #expect(try RewriteTests.size(file) <= before, "the log keeps what it grew to")
            #expect(try await recorder.db.read(RewriteTests.found).mark == 0)
        }

        let next = try Recorder(file: file)
        #expect(next.rewriteFailure == nil)
        #expect(try await next.db.read(Self.found) == Found(mark: 1, freePages: 0, whole: 3990, integrity: "ok"))
        try next.close()
    }
}
