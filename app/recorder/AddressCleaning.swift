import Foundation
internal import GRDB

/// What an opening does about the email addresses that an earlier version left in the store.
nonisolated extension Recorder {
    /// Takes out the email addresses that a version before 1.24.0 kept beside the accounts and one before 1.25.0 kept in
    /// the providers' answers, from the file and from its log, where an earlier write would still spell them.
    ///
    /// It runs at every opening, and is no migration, because a person can go back to such a version, which keeps
    /// addresses again, and then come here again. The accounts' column stays, empty: 1.4.0 names it in each write of its
    /// accounts.
    ///
    /// It can fail, on a full disk or because another program is in the middle of a read, when SQLite refuses to empty the
    /// log. The store then still opens, the answer says why, and the next opening tries again.
    static func forgetAddresses(in db: any DatabaseWriter) -> (any Error)? {
        do {
            try db.writeWithoutTransaction { db in
                try forgetAddresses(db)
            }
            return nil
        } catch {
            return error
        }
    }

    /// The steps of that: the cleaning of the rows, the emptying of the log, and the rewrite of the store when it is due.
    ///
    /// The log is emptied whether a row changed or not, because SQLite cannot empty it while another program reads the
    /// store, and the opening after that one finds no row to change.
    ///
    /// Taking an address out of its row does not take it out of the file. A version before 1.25.0 left what it deleted in
    /// the pages that it set free, and when SQLite moves rows from page to page it can leave an old copy of one in a page
    /// that stays in use, which `secure_delete` does not reach. So the store is written anew at the first opening by this
    /// version, and after every cleaning that changed a row.
    ///
    /// SQLite keeps a number in each store for the app that owns it, `user_version`. Here 1 says that no address was taken
    /// out since the store was last written anew. No version before this one set it, so it is 0 in a store that this one
    /// never opened. The cleaning sets it back to 0 in its own transaction, and it is 1 only once the rewrite is in the
    /// file, so a quit or a crash between the two leaves the rewrite to the next opening. An older version passes over it.
    /// So what an older version deletes after this one wrote the store anew, as when a person removes an account there,
    /// can still be read in the file.
    private static func forgetAddresses(_ db: Database) throws {
        try db.inTransaction {
            let before = db.totalChangesCount
            try db.execute(sql: "UPDATE account SET identityEmail = NULL WHERE identityEmail IS NOT NULL")
            try forgetAddressesInAnswers(db)
            if db.totalChangesCount != before { try db.execute(sql: "PRAGMA user_version = 0") }
            return .commit
        }
        try db.checkpoint(.truncate)
        guard try Int.fetchOne(db, sql: "PRAGMA user_version") == 0 else { return }
        try db.execute(sql: "VACUUM")
        try db.checkpoint(.truncate)
        try db.execute(sql: "PRAGMA user_version = 1")
    }

    /// SQLite's words for an answer that holds an at sign.
    private static let holdsAtSign = EmailAddress.atSigns
        .map { "instr(bytes, x'\($0.utf8.map { String(format: "%02x", $0) }.joined())') > 0" }.joined(separator: " OR ")

    /// Takes the addresses out of the answers that a version before 1.25.0 kept, inside the caller's transaction. Each
    /// asking points at its answer under the new hash.
    ///
    /// The index names the answers that hold an at sign, and SQLite keeps it at every write, an older version's too. So
    /// the opening that makes it reads every answer, and each one after it reads only those few. It is made here and not
    /// by a migration, because a store whose disk has no room for it still has to open: this function then throws, no
    /// answer is cleaned at that opening, and the next one tries again.
    private static func forgetAddressesInAnswers(_ db: Database) throws {
        try db.execute(sql: "CREATE INDEX IF NOT EXISTS answerWithAtSign ON answer (hash) WHERE \(holdsAtSign)")
        for hash in try String.fetchAll(db, sql: "SELECT hash FROM answer WHERE \(holdsAtSign)") {
            guard let bytes = try Data.fetchOne(db, sql: "SELECT bytes FROM answer WHERE hash = ?", arguments: [hash]) else { continue }
            let cleaned = EmailAddress.removed(from: bytes)
            guard cleaned != bytes else { continue }
            try db.execute(sql: "UPDATE asking SET answer = ? WHERE answer = ?", arguments: [try keep(cleaned: cleaned, db), hash])
            try db.execute(sql: "DELETE FROM answer WHERE hash = ?", arguments: [hash])
        }
    }
}
