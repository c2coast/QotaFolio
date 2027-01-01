import Foundation
internal import GRDB
import Kit

/// The removals that are not finished: an account that the list dropped, and that this store or something outside it may
/// still name.
///
/// The write that drops an account's row notes the removal in the same transaction, and does nothing else for it, so it
/// stays small: a history can be most of the store, and a list whose write needed room for that would fail on a disk that
/// has room for the list. The caller then deletes the history with `forget(_:)`, takes the account out of the other places
/// that name it, and says so with `finishRemoval(of:)`. The note stands until then, so a removal that a full disk or a quit
/// cut short is still named at the next launch. It holds the account's id and nothing else of it. While it stands, no
/// asking of the account is kept, and what the app and `qota` read of all accounts leaves this one out.
nonisolated extension Recorder {
    /// Why a step of a removal failed, for the log: SQLite's result code with SQLite's own words for it, or the code of
    /// another error. Not the error's message, which can quote the store.
    public static func reason(_ error: any Error) -> String {
        if let error = error as? DatabaseError { return error.extendedResultCode.description }
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }

    /// The accounts whose removal is not finished, in the order they were removed.
    public func unfinishedRemovals() async throws -> [AccountID] {
        try await db.read { try String.fetchAll($0, sql: "SELECT account FROM removal ORDER BY id").map { AccountID($0) } }
    }

    /// Clears the note of a removal, once its history is deleted, the other places are clean and no asking of it waits to be
    /// recorded. The note is the last row that a removal takes out of the store, so the next opening writes the store anew.
    /// The record of the import from 1.0.0 is not touched, and it can still hold the account's id.
    public func finishRemoval(of account: AccountID) async throws {
        try await db.write { db in
            try db.execute(sql: "DELETE FROM removal WHERE account = ?", arguments: [account.rawValue])
            if db.changesCount > 0 { try Self.takeTheMarkBack(db) }
        }
    }

    /// Removes an account's history: its readings, its askings, and every answer no other asking points to. An answer
    /// that another account was sent too stays, for that account. It is for an account that was removed, and for one that
    /// stays in the list and whose sign-in is now another account's.
    ///
    /// What it deletes goes through the log first, which can grow to most of the store's size. So the log is emptied at the
    /// end, whether the delete was kept or failed on a full disk.
    public func forget(_ account: AccountID) async throws {
        try await db.writeWithoutTransaction { db in
            defer { _ = try? db.checkpoint(.truncate) }
            try db.inTransaction {
                let before = db.totalChangesCount
                try db.execute(sql: "DELETE FROM asking WHERE account = ?", arguments: [account.rawValue])
                try db.execute(sql: "DELETE FROM reading WHERE account = ?", arguments: [account.rawValue])
                try db.execute(sql: "DELETE FROM answer WHERE hash NOT IN (SELECT answer FROM asking WHERE answer IS NOT NULL)")
                if db.totalChangesCount != before { try Self.takeTheMarkBack(db) }
                return .commit
            }
        }
    }

    /// Notes the removal of each account that a new list leaves out. For the transaction that writes the list, before it
    /// does.
    static func noteRemovals(notIn accounts: [Account], _ db: Database) throws {
        let kept = Set(accounts.map(\.id.rawValue))
        for account in try String.fetchAll(db, sql: "SELECT id FROM account ORDER BY position, id") where !kept.contains(account) {
            try db.execute(sql: "INSERT OR IGNORE INTO removal (account) VALUES (?)", arguments: [account])
        }
    }

    /// Whether the account's removal is noted. An asking that was on its way when the account was removed can reach the
    /// store after the row is gone, and this refuses it.
    static func isRemoved(_ account: AccountID, _ db: Database) throws -> Bool {
        try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM removal WHERE account = ?)", arguments: [account.rawValue]) ?? false
    }

    /// SQLite's words for a row whose `account` is none of those whose removal is noted. A store an earlier version wrote,
    /// opened to read only, has no such note.
    static func isNotRemoved(_ db: Database) throws -> String {
        try db.tableExists("removal") ? "account NOT IN (SELECT account FROM removal)" : "1"
    }
}
