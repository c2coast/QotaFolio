import Foundation
internal import GRDB
import Kit
@testable import Store

/// A store for a test: its path in a folder of its own, where no store is yet, what a test does to one so that a removal fails
/// or stands still, and which tables of one still name an account. StoreTests and AppTests both compile this file.
enum Stores {
    static func new() throws -> URL {
        let folder = Scratch.place("store")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "history.sqlite")
    }

    static func remove(_ store: URL) {
        try? FileManager.default.removeItem(at: store.deletingLastPathComponent())
    }

    /// In place of a full disk, a trigger of SQLite's refuses each delete of a reading, or of another table's row, until it is
    /// taken away.
    static func refuseDeletes(_ isRefused: Bool, of table: String = "reading", in recorder: Recorder) async throws {
        try await recorder.db.write { try $0.execute(sql: isRefused
            ? "CREATE TRIGGER full BEFORE DELETE ON \(table) BEGIN SELECT RAISE(ABORT, 'full'); END" : "DROP TRIGGER full") }
    }

    /// In place of a history that takes seconds to delete, the delete of the first reading stands until the test lets it go,
    /// or for twenty seconds.
    static func holdDeletes(in recorder: Recorder) async throws -> HeldDelete {
        let held = HeldDelete()
        try await recorder.db.write { db in
            db.add(function: DatabaseFunction("hold", argumentCount: 0) { _ in
                held.stand()
                return nil
            })
            try db.execute(sql: "CREATE TEMP TRIGGER held BEFORE DELETE ON main.reading BEGIN SELECT hold(); END")
        }
        return held
    }

    final class HeldDelete: @unchecked Sendable {
        private let lock = NSLock(), gate = DispatchSemaphore(value: 0)
        private var began = false, ended = false

        /// The delete has begun and has not been let go.
        var stands: Bool { lock.withLock { began && !ended } }

        func letGo() { gate.signal() }

        fileprivate func stand() {
            guard lock.withLock({ began ? false : { began = true; return true }() }) else { return }
            _ = gate.wait(timeout: .now() + 20)
            lock.withLock { ended = true }
        }
    }

    /// Every table with a row that holds this text in any of its columns.
    static func tables(naming text: String, in recorder: Recorder) async throws -> [String] {
        try await recorder.db.read { db in
            let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name")
            return try tables.filter { table in
                try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\"").contains { "\($0)".contains(text) }
            }
        }
    }
}
