import Foundation
import Kit
@testable import QotaFolioKit
import Store
import Testing

/// An account's id is text, and the name of its sign-in in the Keychain is made from it. A name in any form but the one the
/// Mac keeps is no item's, so an id that is not a UUID in upper case is refused where the name is made. These hold what a
/// refusal costs: the one thing that was asked for, and never an item. Each item here is named by hand.
@MainActor
@Suite("An id that names no sign-in")
struct RefusedNamesTests {
    static let kept = CredentialReference(rawValue: "account/00000000-0000-4000-8000-00000000000A")
    /// The id of the account whose item is `kept`, in the other case.
    static let lowered = AccountID("00000000-0000-4000-8000-00000000000a")

    @Test("A UUID in upper case names its item")
    func named() {
        #expect(CredentialReference(accountID: AccountID("00000000-0000-4000-8000-00000000000A")) == Self.kept)
    }

    @Test("An id in any other form names none", arguments: [
        "00000000-0000-4000-8000-00000000000a", "0000000000004000800000000000000A", "{00000000-0000-4000-8000-00000000000A}",
        " 00000000-0000-4000-8000-00000000000A", "00000000-0000-4000-8000-00000000000A\n", "account/00000000-0000-4000-8000-00000000000A",
        "work", "",
    ])
    func refused(_ id: String) {
        #expect(CredentialReference(accountID: AccountID(id)) == nil)
    }

    @Test("The vault hands out no token for such an id, and removes nothing and says so")
    func theVault() async throws {
        let store = InMemoryItemStore(items: [Self.kept: Bench.fresh])
        let revocations = Revocations()
        let vault = Bench.vault(store, catalog: ListeningCatalog(), revokers: [.anthropic: revocations])

        for ask in [{ _ = try await vault.getValidToken(accountID: Self.lowered) }, { try await vault.deleteTokens(for: Self.lowered) }] {
            let error = await #expect(throws: TokenVaultError.self) { try await ask() }
            guard case .credentialUnavailable? = error else { Issue.record("\(String(describing: error))"); return }
        }
        #expect(store.items == [Self.kept: Bench.fresh])
        #expect(await revocations.revoked.isEmpty)
    }

    /// The sign-in would be stored under no name, and the grant the person had just given would be held by nothing.
    @Test("A sign-in for such an id is refused before the person is asked to sign in, and nothing is kept")
    func aSignIn() async throws {
        let store = InMemoryItemStore()
        let phases = Phases()
        let error = await #expect(throws: TokenVaultError.self) {
            try await Bench.vault(store, catalog: ListeningCatalog()).performStore(
                CredentialStoreRequest(accountID: Self.lowered, provider: .anthropic, purpose: .add),
                using: AskingSignIn(), report: { phases.heard.append($0) })
        }
        guard case .credentialUnavailable? = error else { Issue.record("\(String(describing: error))"); return }
        #expect(phases.heard.isEmpty)
        #expect(store.items.isEmpty)
    }

    @Test("A launch on a store that holds such an id ends, with the list unreadable and every sign-in kept")
    func theLaunch() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "refused-names-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = try Recorder(file: folder.appending(path: "history.sqlite"))
        try await recorder.setAccounts([Kit.Account(id: Self.lowered, provider: .anthropic, name: "Work", order: 0, status: .connected, identity: nil)])
        let store = InMemoryItemStore(items: [Self.kept: Bench.fresh])

        let catalog = AccountCatalog(recorder: recorder)
        await catalog.load()
        let reconnected = await LaunchSweep.run(catalog: catalog, vault: Bench.vault(store, catalog: catalog))

        #expect(catalog.loadState == .unreadable && reconnected.isEmpty)
        #expect(catalog.recoveryAdvisory == .credentialsWithoutCatalog(count: 1))
        #expect(store.items == [Self.kept: Bench.fresh])
    }

    /// The door keeps such an account out of the catalog. Were one in it, a sweep that left it out would delete its sign-in.
    @Test("The sweep asks nothing of any account when one of them has such an id")
    func theSweep() {
        let work = Account(id: AccountID("00000000-0000-4000-8000-00000000000A"), provider: .anthropic, name: "Work", order: 0,
                           status: .connected, identity: nil)
        let home = Account(id: Self.lowered, provider: .anthropic, name: "Home", order: 1, status: .connected, identity: nil)
        #expect(LaunchSweep.records(from: [work])?.map(\.reference) == [Self.kept])
        #expect(LaunchSweep.records(from: [work, home]) == nil)
    }

    @Test("A launch on a loaded list that holds such an id deletes no sign-in, and says so in the advisory and the log")
    func theStop() async {
        let items = [Self.kept: Bench.fresh, Bench.item(Bench.home): Bench.fresh]
        let store = InMemoryItemStore(items: items)
        let catalog = LoadedList(accounts: [Account(id: Self.lowered, provider: .anthropic, name: "Home", order: 0,
                                                    status: .connected, identity: nil)])
        let lines = Lines()
        _ = await LaunchSweep.run(catalog: catalog, vault: Bench.vault(store, catalog: ListeningCatalog(), log: lines))

        #expect(store.items == items)
        #expect(catalog.recoveryAdvisory == .credentialStoreUnreachable)
        #expect(lines.line(coded: "credential.reference.refused") != nil)
    }
}

/// A loaded list with the accounts it is given, which may include one that the real catalog's door would not let in. It takes no
/// change but the advisory, and says nothing, as the real one does when it declines.
@MainActor
final class LoadedList: AccountCataloging {
    let accounts: [Account]
    let pendingReservationCount = 0
    let loadState = CatalogLoadState.loaded
    private(set) var recoveryAdvisory: CatalogRecoveryAdvisory?

    init(accounts: [Account]) { self.accounts = accounts }

    func setRecoveryAdvisory(_ advisory: CatalogRecoveryAdvisory?) { recoveryAdvisory = advisory }
    func reserveAddSlot(name: String, provider: Provider) throws -> AccountID { throw AccountCatalogError.catalogUnreadable }
    func finalizeAdd(_ pendingID: AccountID, revision: CredentialRevision) throws {}
    func releaseReservation(_ pendingID: AccountID) {}
    func remove(_ id: AccountID) {}
    func rename(_ id: AccountID, to name: String) {}
    func reorder(_ orderedIDs: [AccountID]) {}
    func markConnected(_ id: AccountID, revision: CredentialRevision) {}
    func markNeedsReauthentication(_ id: AccountID, failedRevision: CredentialRevision?) {}
    func recordProviderIdentity(_ identity: Account.ProviderIdentity?, inDoubt: Bool, for id: AccountID) {}
    func drainPendingCommits() async {}
}

/// A sign-in that reports a phase as soon as it is asked for tokens.
private struct AskingSignIn: OAuthTokenAcquirer {
    let provider = Provider.anthropic

    func acquireTokens(report: @MainActor @Sendable @escaping (AccountFlowPhase) -> Void) async throws -> OAuthTokenSet {
        await report(.starting)
        throw CancellationError()
    }
}
