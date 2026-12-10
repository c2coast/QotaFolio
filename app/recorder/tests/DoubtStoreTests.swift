import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The store's third migration: an account's identity in doubt goes in and comes back, a store of an
/// earlier version opened to read only has none, and version 1.4.0 still opens the store and rewrites
/// its accounts as it always did, leaving each mark with its account. Each expected value is
/// worked by hand.
@Suite("The store and an identity in doubt")
struct DoubtStoreTests {
    let work = Kit.AccountID("00000000-0000-4000-8000-00000000000A")
    let home = Kit.AccountID("00000000-0000-4000-8000-00000000000B")
    let identity = Account.ProviderIdentity(accountKey: "acct-1", organizationKey: "org-1", emailAddress: "person@example.com")

    func account(_ id: Kit.AccountID, _ name: String, order: Int, inDoubt: Bool) -> Account {
        Account(id: id, provider: .anthropic, name: name, order: order, status: .connected, identity: identity, identityInDoubt: inDoubt)
    }

    @Test("An identity in doubt is kept with its account, and a later list without the doubt clears it")
    func roundTrip() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let doubted = [account(work, "Work", order: 0, inDoubt: true), account(home, "Home", order: 1, inDoubt: false)]
        try await recorder.setAccounts(doubted)
        #expect(try await recorder.accounts() == .held(doubted))
        let settled = [account(work, "Work", order: 0, inDoubt: false), account(home, "Home", order: 1, inDoubt: false)]
        try await recorder.setAccounts(settled)
        #expect(try await recorder.accounts() == .held(settled))
    }

    @Test("A doubt with no identity is not kept: there is nothing to ask again about")
    func noIdentityNoDoubt() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let bare = Account(id: work, provider: .openai, name: "Work", order: 0, status: .connected, identity: nil, identityInDoubt: true)
        try await recorder.setAccounts([bare])
        #expect(try await recorder.accounts() == .held([
            Account(id: work, provider: .openai, name: "Work", order: 0, status: .connected, identity: nil),
        ]))
    }

    @Test("A store at the second migration opened to read only reads its accounts with no doubt, and is not migrated")
    func readingAStoreAtTheSecond() async throws {
        let file = try LegacyFolder().store
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool, upTo: "2")
        try await pool.write { db in
            try db.execute(sql: """
                INSERT INTO account (id, provider, name, position, status, identityAccount, identityOrganization, identityEmail)
                  VALUES (?, 'anthropic', 'Work', 0, 'connected', 'acct-1', 'org-1', 'person@example.com');
                UPDATE store SET heldAccounts = 1;
                """, arguments: [work.rawValue])
        }
        try pool.close()

        let reader = try Recorder(readingOnly: file)
        #expect(try await reader.accounts() == .held([account(work, "Work", order: 0, inDoubt: false)]))
        try reader.close()
        let check = try DatabasePool(path: file.path)
        #expect(try await check.read { try Recorder.schema.appliedMigrations($0) } == ["1", "2"])
        try check.close()
    }

    @Test("Version 1.4.0 opens a store with the third migration and rewrites the accounts, and a mark stays with its account")
    func goingBack() async throws {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        try await recorder.setAccounts([account(work, "Work", order: 0, inDoubt: true), account(home, "Home", order: 1, inDoubt: true)])
        try recorder.close()

        // 1.4.0's migrator registers the first migration alone, and its catalog writes the account table
        // whole, as its `setAccounts` did: here it renames Work and removes Home.
        let old = {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("1") { _ in Issue.record("1.4.0 ran the first migration again") }
            return migrator
        }()
        let pool = try DatabasePool(path: file.path)
        try old.migrate(pool)
        try await pool.write { db in
            #expect(try old.hasCompletedMigrations(db))
            try db.execute(sql: """
                DELETE FROM account;
                INSERT INTO account (id, provider, name, position, status, failedRevision, identityAccount, identityOrganization, identityEmail)
                  VALUES (?, 'anthropic', 'Office', 0, 'connected', NULL, 'acct-1', 'org-1', 'person@example.com');
                UPDATE store SET heldAccounts = 1;
                """, arguments: [work.rawValue])
        }
        try pool.close()

        // Back in this version, Work's mark stands, and Home's, whose account is gone, reads as nothing
        // and goes at the next write.
        let back = try Recorder(file: file)
        let office = account(work, "Office", order: 0, inDoubt: true)
        #expect(try await back.accounts() == .held([office]))
        try await back.setAccounts([office])
        #expect(try await back.db.read { try String.fetchAll($0, sql: "SELECT account FROM identityInDoubt") } == [work.rawValue])
        try back.close()
    }
}
