import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The email address that each version before 1.24.0 kept beside an account. The store of this version holds none, and
/// version 1.4.0 still opens it. The stores are written by hand, as those versions wrote them: the same nine columns since
/// 1.4.0, with NULL for an address the provider did not send.
@Suite("The store keeps no email address")
struct AddressTests {
    static let address = "person@example.com"
    let work = AccountID("00000000-0000-4000-8000-00000000000A")
    let home = AccountID("00000000-0000-4000-8000-00000000000B")
    let codex = AccountID("00000000-0000-4000-8000-00000000000C")
    let revision = "00000000-0000-4000-8000-0000000000C0"

    /// The migrator of version 1.4.0, which registers the first migration alone.
    static let old: DatabaseMigrator = {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("1") { _ in Issue.record("1.4.0 ran the first migration again") }
        return migrator
    }()

    static func holdsAddress(_ file: URL, _ address: String = address) throws -> Bool {
        let folder = file.deletingLastPathComponent()
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(file.lastPathComponent) }
            .contains { try Data(contentsOf: $0).range(of: Data(address.utf8)) != nil }
    }

    /// Each row of the accounts, as text, column by column, but the address.
    static func rows(_ db: Database) throws -> [[String]] {
        try Row.fetchAll(db, sql: "SELECT * FROM account ORDER BY position").map { row in
            row.filter { $0.0 != "identityEmail" }.map { "\($0.0)=\($0.1)" }
        }
    }

    /// Two Claude accounts with an address, one with an organization and one that needs a new sign-in, and a ChatGPT account,
    /// which never had one.
    func write(_ db: Database) throws {
        try db.execute(sql: """
            DELETE FROM account;
            INSERT INTO account (id, provider, name, position, status, failedRevision, identityAccount, identityOrganization, identityEmail) VALUES
              (?, 'anthropic', 'Work', 0, 'connected', NULL, 'acct-1', 'org-1', ?),
              (?, 'anthropic', 'Café 家', 1, 'needsSignIn', ?, 'acct-2', NULL, ?),
              (?, 'openai', 'ChatGPT', 2, 'connected', NULL, 'sha256:89bf', NULL, NULL);
            UPDATE store SET heldAccounts = 1;
            """, arguments: [work.rawValue, Self.address, home.rawValue, revision, Self.address, codex.rawValue])
    }

    var accounts: [Account] {
        [Account(id: work, provider: .anthropic, name: "Work", order: 0, status: .connected, identity: .init(accountKey: "acct-1", organizationKey: "org-1")),
         Account(id: home, provider: .anthropic, name: "Café 家", order: 1, status: .needsSignIn(failedRevision: revision),
                 identity: .init(accountKey: "acct-2", organizationKey: nil)),
         Account(id: codex, provider: .openai, name: "ChatGPT", order: 2, status: .connected, identity: .init(accountKey: "sha256:89bf", organizationKey: nil))]
    }

    @Test("A store of an earlier version holds no address once this one has opened it, and each account is otherwise letter for letter what it was",
          arguments: ["1", "2", "3", "4"])
    func opened(migration: String) async throws {
        let file = try LegacyFolder().store
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool, upTo: migration)
        let before = try await pool.write { db in
            try write(db)
            return try Self.rows(db)
        }
        try pool.close()
        #expect(try Self.holdsAddress(file))

        let recorder = try Recorder(file: file)
        #expect(try !Self.holdsAddress(file), "an address is in the file or its log")
        #expect(try await recorder.accounts() == .held(accounts))
        #expect(try await recorder.db.read(Self.rows) == before && before.count == 3 && before[0].count == 8)
        try recorder.close()
        #expect(try !Self.holdsAddress(file))
    }

    /// `qota` or a tool reads the store at the moment the app opens it. SQLite can then not empty its log, and the account's
    /// row still stands with its address in the file. The first recorder is not closed, as after a crash, because a clean
    /// close would empty the log.
    @Test("An address that stayed because another program was reading the store is gone from its files after the next opening")
    func whileAnotherProgramReads() async throws {
        let file = try LegacyFolder().store
        let pool = try DatabasePool(path: file.path)
        try Recorder.schema.migrate(pool)
        try await pool.write(write)
        try pool.close()

        var configuration = Configuration()
        configuration.allowsUnsafeTransactions = true
        let reader = try DatabaseQueue(path: file.path, configuration: configuration)
        try await reader.writeWithoutTransaction { db in
            try db.execute(sql: "BEGIN")
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM account") == 3)
        }
        let first = try Recorder(file: file)
        #expect(first.addressesLeft != nil)
        #expect(try Self.holdsAddress(file))
        try await reader.writeWithoutTransaction { try $0.execute(sql: "COMMIT") }

        let second = try Recorder(file: file)
        #expect(try !Self.holdsAddress(file), "an address is in the file or its log")
        #expect(second.addressesLeft == nil)
        #expect(try await second.accounts() == .held(accounts))
        try second.close()
        try first.close()
        try reader.close()
    }

    @Test("Version 1.4.0 opens the store and reads each account with no address, and one it writes is gone when this version opens it again")
    func goingBack() async throws {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        try await recorder.setAccounts(accounts)
        try recorder.close()

        // 1.4.0's `accounts` reads the account's identity from these three columns, and its `setAccounts` writes all nine.
        let pool = try DatabasePool(path: file.path)
        try Self.old.migrate(pool)
        try await pool.write { db in
            #expect(try Self.old.hasCompletedMigrations(db))
            let read = try Row.fetchAll(db, sql: "SELECT * FROM account ORDER BY position, id").map { row in
                [row["identityAccount"], row["identityOrganization"], row["identityEmail"]] as [String?]
            }
            #expect(read == [["acct-1", "org-1", nil], ["acct-2", nil, nil], ["sha256:89bf", nil, nil]])
            try write(db)
        }
        try pool.close()
        #expect(try Self.holdsAddress(file))

        let back = try Recorder(file: file)
        #expect(try await back.accounts() == .held(accounts))
        #expect(try !Self.holdsAddress(file))
        try back.close()
    }

    @Test("An upgrade from 1.0.0 does not carry the address its catalog holds")
    func fromTheFirstVersion() async throws {
        let folder = try LegacyFolder()
        try Upgrade.write(into: folder)
        let recorder = try Recorder(file: folder.store)
        _ = try await recorder.migrate(from: [folder.folder], at: Upgrade.start)
        #expect(try await recorder.accounts() == .held(Upgrade.accounts))
        #expect(try !Self.holdsAddress(folder.store))
        try recorder.close()
    }
}
