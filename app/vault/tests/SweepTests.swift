import Foundation
@testable import QotaFolioKit
import QotaFolioModel
import Testing

/// The sweep at launch, as the runtime sees it: what it scanned, what it did to the items, what it told
/// the catalog, and whether it finished. Each expected value is worked by hand from the rule. An item no
/// account names goes. An account whose item is missing, or holds another provider's sign-in, needs a
/// new sign-in. An account waiting for one whose item holds a newer revision is connected again. An item
/// that does not read is left alone. And a store that refuses to list, or to hand over an item, stops the
/// sweep before it deletes anything.
@MainActor
@Suite("The sweep")
struct SweepTests {
    static let broken = AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000000E")!)
    static let orphan = CredentialReference(rawValue: "account/00000000-0000-4000-8000-00000000000F")

    static func record(
        _ account: AccountID, _ provider: AccountProvider, failed: CredentialRevision? = nil
    ) -> CredentialReconcileRecord {
        CredentialReconcileRecord(reference: Bench.item(account), accountID: account, provider: provider, failedRevision: failed)
    }

    static let newer = Envelopes.anthropic(
        revision: Bench.second, receivedAt: Bench.now - 600, access: "access-2", refresh: "refresh-2", expiresAt: Bench.now + 27_000
    )

    @Test("The sweep deletes the orphan, reconnects the newer sign-in, asks for the missing ones, and leaves the unreadable one")
    func decisions() async throws {
        let store = InMemoryItemStore(items: [
            Bench.item(Bench.work): Bench.fresh,
            Bench.item(Bench.home): Self.newer,
            Bench.item(Bench.spare): Bench.fresh,
            Bench.item(Self.broken): Envelopes.garbage,
            Self.orphan: Bench.fresh,
        ])
        let catalog = ListeningCatalog()
        let vault = Bench.vault(store, catalog: catalog)
        let records = [
            Self.record(Bench.work, .anthropic),
            Self.record(Bench.home, .anthropic, failed: Bench.first),
            Self.record(Bench.gone, .openai),
            Self.record(Bench.spare, .openai),
            Self.record(Self.broken, .anthropic),
        ]

        #expect(await vault.scanStoredCredentials() == .enumerated([
            Bench.item(Bench.work), Bench.item(Bench.home), Bench.item(Bench.spare), Bench.item(Self.broken), Self.orphan,
        ]))
        let outcome = await vault.reconcile(records)

        #expect(outcome == .completed(reauthenticated: [Bench.home: Bench.second]))
        #expect(Set(store.items.keys) == [
            Bench.item(Bench.work), Bench.item(Bench.home), Bench.item(Bench.spare), Bench.item(Self.broken),
        ])
        #expect(store.items[Bench.item(Self.broken)] == Envelopes.garbage)
        #expect(Set(catalog.heard) == [
            .connected(Bench.home, Bench.second),
            .needsReauthentication(Bench.gone, nil),
            .needsReauthentication(Bench.spare, nil),
        ])
        #expect(catalog.heard.count == 3)
    }

    @Test("A store that lists its items but will not hand one over stops the sweep, and nothing is deleted")
    func partialRead() async throws {
        let store = InMemoryItemStore(items: [Bench.item(Bench.work): Bench.fresh, Self.orphan: Bench.fresh])
        store.refuse([.read])
        let catalog = ListeningCatalog()
        let vault = Bench.vault(store, catalog: catalog)

        #expect(await vault.scanStoredCredentials() == .enumerated([Bench.item(Bench.work), Self.orphan]))
        let outcome = await vault.reconcile([Self.record(Bench.work, .anthropic), Self.record(Bench.gone, .openai)])

        #expect(outcome == .aborted(.itemReadRefused, reauthenticated: [:]))
        #expect(Set(store.items.keys) == [Bench.item(Bench.work), Self.orphan])
        #expect(catalog.heard.isEmpty)
    }

    @Test("A store that will not list its items is scanned as unavailable, and the sweep deletes nothing")
    func listingRefused() async throws {
        let store = InMemoryItemStore(items: [Self.orphan: Bench.fresh])
        store.refuse([.list])
        let catalog = ListeningCatalog()
        let vault = Bench.vault(store, catalog: catalog)

        #expect(await vault.scanStoredCredentials() == .unavailable)
        #expect(await vault.reconcile([Self.record(Bench.gone, .openai)]) == .aborted(.enumerationRefused, reauthenticated: [:]))
        #expect(Set(store.items.keys) == [Self.orphan])
        #expect(catalog.heard.isEmpty)
    }

    @Test("A store that will not delete the orphan stops the sweep, which says so")
    func deleteRefused() async throws {
        let store = InMemoryItemStore(items: [Bench.item(Bench.work): Bench.fresh, Self.orphan: Bench.fresh])
        store.refuse([.delete])
        let vault = Bench.vault(store, catalog: ListeningCatalog())

        let outcome = await vault.reconcile([Self.record(Bench.work, .anthropic)])

        guard case .aborted(.itemDeleteRefused, _) = outcome else { Issue.record("\(outcome)"); return }
        #expect(Set(store.items.keys) == [Bench.item(Bench.work), Self.orphan])
    }
}
