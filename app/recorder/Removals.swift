import Foundation
internal import GRDB
import Kit

/// The removals that are not finished: an account that the list dropped, and that something outside the store may still
/// name.
///
/// The write that drops an account's row deletes its history and notes the removal, in one transaction, so the store never
/// holds half of a removal. The note stands until the caller has taken the account out of the other places that name it,
/// and says so with `finishRemoval(of:)`. A removal that a full disk or a quit cut short is therefore still named at the next
/// launch. The note holds the account's id and nothing else of it.
nonisolated extension Recorder {
    /// The accounts whose removal is not finished, in the order they were removed.
    public func unfinishedRemovals() async throws -> [AccountID] {
        try await db.read { try String.fetchAll($0, sql: "SELECT account FROM removal ORDER BY id").map { AccountID($0) } }
    }

    /// Clears the note of a removal, once nothing outside the store names the account and no asking of it waits to be
    /// recorded.
    public func finishRemoval(of account: AccountID) async throws {
        try await db.write { try $0.execute(sql: "DELETE FROM removal WHERE account = ?", arguments: [account.rawValue]) }
    }

    /// Deletes what the store holds of the accounts that a new list leaves out, and notes each removal. For the
    /// transaction that writes the list, before it does.
    static func removeAccounts(notIn accounts: [Account], _ db: Database) throws {
        let kept = Set(accounts.map(\.id.rawValue))
        let removed = try String.fetchAll(db, sql: "SELECT id FROM account ORDER BY position, id").filter { !kept.contains($0) }
        for account in removed {
            try db.execute(sql: "INSERT OR IGNORE INTO removal (account) VALUES (?)", arguments: [account])
            try forget(AccountID(account), db)
        }
    }

    /// Whether the account's removal is noted. An asking that was on its way when the account was removed can reach the
    /// store after the row is gone, and this refuses it.
    static func isRemoved(_ account: AccountID, _ db: Database) throws -> Bool {
        try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM removal WHERE account = ?)", arguments: [account.rawValue]) ?? false
    }
}
