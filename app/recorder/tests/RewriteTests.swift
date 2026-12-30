import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The one time that the store is written anew, at the first opening by version 1.25.0 or a later one, because an earlier
/// version left what it deleted in the free pages. `user_version` is 1 once it is done. The stores are written by hand.
@Suite("The store is written anew once")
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
}
