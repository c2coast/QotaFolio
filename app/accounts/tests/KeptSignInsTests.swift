import Foundation
import Kit
@testable import QotaFolioKit
import QotaFolioModel
import Store
import Testing

/// The launch's sweep between the two places that name a sign-in: the store, which holds an account's id and its
/// refused revision as text in upper case, and the Keychain, which names each item from the id and holds the revision
/// in the item. The sweep deletes every item no account names. So an id that becomes a name in any other form makes
/// every sign-in an orphan, and all of them are deleted at the next launch.
///
/// The accounts, the items' names and what the store holds after are written by hand as a Mac keeps them.
@MainActor
@Suite("The sign-ins a Mac keeps, at the launch's sweep")
struct KeptSignInsTests {
    static let work = CredentialReference(rawValue: "account/00000000-0000-4000-8000-00000000000A")
    static let home = CredentialReference(rawValue: "account/00000000-0000-4000-8000-00000000000B")
    static let studio = CredentialReference(rawValue: "account/00000000-0000-4000-8000-00000000000D")
    static let orphan = CredentialReference(rawValue: "account/00000000-0000-4000-8000-00000000000F")

    static func kept(_ id: String, _ name: String, order: Int, status: Kit.Account.Status) -> Kit.Account {
        Kit.Account(id: Kit.AccountID(id), provider: .anthropic, name: name, order: order, status: status, identity: nil)
    }

    /// Home's item holds the revision that was refused, so it still needs a sign-in. Studio's holds a later one, a
    /// sign-in that landed and was not recorded, so it is connected again.
    @Test("The sweep keeps the sign-in of every account of the store, and knows a refused one from a later one")
    func theSweep() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "kept-sign-ins-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = try Recorder(file: folder.appending(path: "history.sqlite"))
        let refused = Kit.Account.Status.needsSignIn(failedRevision: "00000000-0000-4000-8000-0000000000C1")
        try await recorder.setAccounts([
            Self.kept("00000000-0000-4000-8000-00000000000A", "Work", order: 0, status: .connected),
            Self.kept("00000000-0000-4000-8000-00000000000B", "Home", order: 1, status: refused),
            Self.kept("00000000-0000-4000-8000-00000000000D", "Studio", order: 2, status: refused),
        ])
        let first = CredentialRevision(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000C1")!)
        let second = CredentialRevision(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000C2")!)
        func item(_ revision: CredentialRevision) -> Data {
            Envelopes.anthropic(revision: revision, receivedAt: Bench.now - 600, access: "access", refresh: "refresh", expiresAt: Bench.now + 27_000)
        }
        let items = InMemoryItemStore(items: [
            Self.work: item(first), Self.home: item(first), Self.studio: item(second), Self.orphan: item(first),
        ])

        let catalog = AccountCatalog(recorder: recorder)
        await catalog.load()
        let reconnected = await LaunchSweep.run(catalog: catalog, vault: Bench.vault(items, catalog: catalog))

        #expect(Set(items.items.keys) == [Self.work, Self.home, Self.studio])
        #expect(Array(reconnected.values) == [second])
        #expect(try await recorder.accounts() == .held([
            Self.kept("00000000-0000-4000-8000-00000000000A", "Work", order: 0, status: .connected),
            Self.kept("00000000-0000-4000-8000-00000000000B", "Home", order: 1, status: refused),
            Self.kept("00000000-0000-4000-8000-00000000000D", "Studio", order: 2, status: .connected),
        ]))
    }
}
