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
    /// A version before 1.25.0 left what it deleted in the pages that it set free, so a store with free pages is written
    /// anew without them, once. SQLite keeps a number in each store for the app that owns it, `user_version`. No version
    /// before this one set it, so it is 0 until the rewrite is done and in the file, and 1 from then on. An older version
    /// passes over it. So an account that a person removes in an older version, after this one marked the store, leaves
    /// pages that are not written over again.
    private static func forgetAddresses(_ db: Database) throws {
        try db.execute(sql: "UPDATE account SET identityEmail = NULL WHERE identityEmail IS NOT NULL")
        try forgetAddressesInAnswers(db)
        try db.checkpoint(.truncate)
        guard try Int.fetchOne(db, sql: "PRAGMA user_version") == 0 else { return }
        if try Int.fetchOne(db, sql: "PRAGMA freelist_count") != 0 {
            try db.execute(sql: "VACUUM")
            try db.checkpoint(.truncate)
        }
        try db.execute(sql: "PRAGMA user_version = 1")
    }

    /// SQLite's words for an answer that holds an at sign.
    private static let holdsAtSign = EmailAddress.atSigns
        .map { "instr(bytes, x'\($0.utf8.map { String(format: "%02x", $0) }.joined())') > 0" }.joined(separator: " OR ")

    /// Takes the addresses out of the answers that a version before 1.25.0 kept, all or none. Each asking points at its
    /// answer under the new hash.
    ///
    /// The index names the answers that hold an at sign, and SQLite keeps it at every write, an older version's too. So
    /// the opening that makes it reads every answer, and each one after it reads only those few. It is made here and not
    /// by a migration, because a store whose disk has no room for it still has to open: this function then throws, no
    /// answer is cleaned at that opening, and the next one tries again.
    private static func forgetAddressesInAnswers(_ db: Database) throws {
        try db.execute(sql: "CREATE INDEX IF NOT EXISTS answerWithAtSign ON answer (hash) WHERE \(holdsAtSign)")
        try db.inTransaction {
            for hash in try String.fetchAll(db, sql: "SELECT hash FROM answer WHERE \(holdsAtSign)") {
                guard let bytes = try Data.fetchOne(db, sql: "SELECT bytes FROM answer WHERE hash = ?", arguments: [hash]) else { continue }
                let cleaned = EmailAddress.removed(from: bytes)
                guard cleaned != bytes else { continue }
                try db.execute(sql: "UPDATE asking SET answer = ? WHERE answer = ?", arguments: [try keep(cleaned: cleaned, db), hash])
                try db.execute(sql: "DELETE FROM answer WHERE hash = ?", arguments: [hash])
            }
            return .commit
        }
    }
}
