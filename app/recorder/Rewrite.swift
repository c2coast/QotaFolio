import Foundation
internal import GRDB

/// The rewrite of the store that takes what was deleted out of its files.
nonisolated extension Recorder {
    /// Writes the store anew when something was taken out of it since it was last written anew: an account's history, or the
    /// note of its removal.
    ///
    /// Each opening asks. It can fail, on a full disk or because another program is in the middle of a read, when SQLite
    /// refuses to empty the log. The store then still opens, the answer says why, and the next opening tries again.
    ///
    /// A rewrite that fails leaves in the log what it had written so far, which can be the store's own size. So the log is
    /// emptied as the last thing, whatever happened, and as the first thing too, because then a rewrite that fails leaves
    /// nothing in it to keep. That alone does not serve a full disk: SQLite cannot open a store on a disk with no room, and
    /// a Mac refuses even to shorten a file there. So nothing starts on a disk that it could fill, as `needRoom` says.
    static func rewriteIfDue(_ db: any DatabaseWriter, room: () throws -> Int) -> (any Error)? {
        do {
            try db.writeWithoutTransaction { db in
                defer { _ = try? db.checkpoint(.truncate) }
                _ = try? db.checkpoint(.truncate)
                guard try Int.fetchOne(db, sql: "PRAGMA user_version") == 0 else { return }
                try needRoom(db, room)
                try rewrite(db)
            }
            return nil
        } catch {
            return error
        }
    }

    /// The rewrite, and the mark that it is done.
    ///
    /// Taking a row out does not take it out of the file: when SQLite moves rows from page to page it can leave an old copy of
    /// one in a page that stays in use, which `secure_delete` does not reach. So the whole store is written anew.
    ///
    /// SQLite keeps a number in each store for the app that owns it, `user_version`. Here 1 says that nothing was taken out
    /// of the store since it was last written anew. A new store starts at 0, and its first opening writes it anew while it is
    /// empty. `takeTheMarkBack` sets it to 0 in the transaction that takes something out, and it is 1 only once the rewrite is
    /// in the file, so a quit or a crash between the two leaves the rewrite to the next opening.
    private static func rewrite(_ db: Database) throws {
        try db.checkpoint(.truncate)
        try db.execute(sql: "VACUUM")
        try db.checkpoint(.truncate)
        try db.execute(sql: "PRAGMA user_version = 1")
    }

    /// Says, inside the transaction that takes something out of the store, that the next opening writes the store anew.
    static func takeTheMarkBack(_ db: Database) throws {
        try db.execute(sql: "PRAGMA user_version = 0")
    }

    /// Refuses the rewrite on a disk that it could fill. SQLite's manual says that a rewrite can take twice the store's size,
    /// for a file of its own and for the log. The rest is for what other programs write meanwhile.
    private static func needRoom(_ db: Database, _ room: () throws -> Int) throws {
        let size = try Int.fetchOne(db, sql: "SELECT page_count * page_size FROM pragma_page_count, pragma_page_size") ?? 0
        let (free, needed) = (try room(), 2 * size + 100_000_000)
        guard free >= needed else {
            throw Refused(description: "taking what was deleted out of the store's files needs \(needed) bytes of free disk, and \(free) are free")
        }
    }
}
