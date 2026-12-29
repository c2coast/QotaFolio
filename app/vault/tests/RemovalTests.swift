import Foundation
@testable import QotaFolioKit
import QotaFolioModel
import Testing

/// The end of a grant, as Uninstall and Disconnect see it. Uninstall deletes every item,
/// those it cannot read too, and only then revokes, at the providers that can revoke, the grants it
/// read before the delete. Disconnect does the same for one account. Anthropic can revoke and ChatGPT
/// cannot, so in each case worked here exactly the Anthropic refresh tokens reach a revoke.
@MainActor
@Suite("The end of a grant")
struct RemovalTests {
    static let homeSignIn = Envelopes.openai(
        revision: Bench.second, receivedAt: Bench.now - 600, access: "access-home", refresh: "refresh-home",
        account: "account-home", accessExpiresAt: nil
    )

    static func items() -> [CredentialReference: Data] {
        [
            Bench.item(Bench.work): Bench.fresh,
            Bench.item(Bench.home): homeSignIn,
            Bench.item(Bench.gone): Envelopes.garbage,
        ]
    }

    @Test("Uninstall deletes every item, the unreadable one too, then revokes the grants that can be revoked")
    func removeMyData() async throws {
        let store = InMemoryItemStore(items: Self.items())
        let revocations = Revocations()
        let vault = Bench.vault(store, catalog: ListeningCatalog(), revokers: [.anthropic: revocations])

        let removal = await vault.endEveryGrant()
        #expect(removal.credentialsDeleted)
        #expect(store.items.isEmpty)

        await removal.awaitRevocations()
        #expect(await revocations.revoked == ["refresh-1"])
    }

    @Test("Uninstall that the store refuses says the sign-ins were not deleted, and still revokes")
    func removeMyDataRefused() async throws {
        let store = InMemoryItemStore(items: Self.items())
        store.refuse([.delete])
        let revocations = Revocations()
        let vault = Bench.vault(store, catalog: ListeningCatalog(), revokers: [.anthropic: revocations])

        let removal = await vault.endEveryGrant()
        #expect(!removal.credentialsDeleted)
        #expect(store.items.count == 3)

        await removal.awaitRevocations()
        #expect(await revocations.revoked == ["refresh-1"])
    }

    @Test("Uninstall on a store that will not hand its items over still deletes them all")
    func removeMyDataUnread() async throws {
        let store = InMemoryItemStore(items: Self.items())
        store.refuse([.read])
        let revocations = Revocations()
        let vault = Bench.vault(store, catalog: ListeningCatalog(), revokers: [.anthropic: revocations])

        let removal = await vault.endEveryGrant()
        #expect(removal.credentialsDeleted)
        #expect(store.items.isEmpty)

        await removal.awaitRevocations()
        #expect(await revocations.revoked.isEmpty)
    }

    @Test("Disconnect deletes the one account's item, leaves the others, and revokes its grant")
    func disconnect() async throws {
        let store = InMemoryItemStore(items: Self.items())
        let revocations = Revocations()
        let vault = Bench.vault(store, catalog: ListeningCatalog(), revokers: [.anthropic: revocations])

        try await vault.deleteTokens(for: Bench.work)

        #expect(Set(store.items.keys) == [Bench.item(Bench.home), Bench.item(Bench.gone)])
        #expect(await revocations.revoked == ["refresh-1"])
        await #expect(throws: TokenVaultError.self) { try await vault.getValidToken(accountID: Bench.work) }
    }
}
