import Foundation
import Kit
import QotaFolioCore
@testable import QotaFolioKit
import QotaFolioModel
import Store
import Testing

/// The rules of the list, and what a write leaves, on a store in a temporary folder. Each expected
/// value is worked by hand from the rule: twenty accounts at most, the order renumbered from 0, a name
/// trimmed and never empty, a reorder an exact permutation, a change that changes nothing writes
/// nothing, and a write that fails leaves memory and the store agreeing.
@MainActor
@Suite("The catalog on the store")
struct AccountCatalogTests {
    let revision = CredentialRevision(rawValue: UUID(uuidString: StoredAccountsTests.revision)!)

    /// What the catalog said to the log: one code a change, as written.
    final class Codes: RedactingLog, @unchecked Sendable {
        private let lock = NSLock()
        private var codes: [String] = []
        func emit(_ event: DiagEvent) {
            lock.withLock { codes.append(event.machineErrorCode.map { "\($0)" } ?? "") }
        }
        var written: Int { lock.withLock { codes.filter { $0 == "catalog.persisted" }.count } }
    }

    /// A catalog on a store that holds Work and Home, in that order.
    func twoAccounts() async throws -> (AccountCatalog, Recorder, Codes, URL) {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        try await recorder.setAccounts([
            StoredAccountsTests.kept(StoredAccountsTests.work, "Work", order: 0),
            StoredAccountsTests.kept(StoredAccountsTests.home, "Home", order: 1),
        ])
        let codes = Codes()
        let catalog = AccountCatalog(recorder: recorder, log: codes)
        await catalog.load()
        return (catalog, recorder, codes, file)
    }

    func stored(_ recorder: Recorder) async throws -> [String] {
        guard case .loaded(let accounts) = StoredAccounts(try await recorder.accounts()) else { return ["not loaded"] }
        return accounts.map { "\($0.displayOrder) \($0.name)" }
    }

    @Test("An add on a store that never held an account is kept, trimmed and first, and the list is loaded")
    func firstAdd() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let catalog = AccountCatalog(recorder: recorder)
        await catalog.load()
        #expect(catalog.loadState == .missing)
        let id = try catalog.reserveAddSlot(name: "  Work  ", provider: .openai)
        #expect(catalog.pendingReservationCount == 1 && catalog.accounts.isEmpty)
        try catalog.finalizeAdd(id, revision: revision)
        await catalog.drainPendingCommits()
        #expect(catalog.loadState == .loaded && catalog.pendingReservationCount == 0)
        #expect(try await stored(recorder) == ["0 Work"])
        #expect(try await recorder.accounts() == .held([Kit.Account(id: Kit.AccountID(id), provider: .openai, name: "Work", order: 0,
                                                                     status: .connected, identity: nil)]))
    }

    @Test("Twenty accounts at most, the adds under way counted")
    func twentyAtMost() async throws {
        let (catalog, _, _, _) = try await twoAccounts()
        for _ in 0..<18 { _ = try catalog.reserveAddSlot(name: "More", provider: .anthropic) }
        #expect(catalog.accounts.count + catalog.pendingReservationCount == 20)
        #expect(throws: AccountCatalogError.self) { try catalog.reserveAddSlot(name: "One more", provider: .anthropic) }
    }

    @Test("The sentence that refuses one account more says the cap in words")
    func refusalSaysTheCap() {
        #expect(addFlowRefusalReason(.accountLimitReached) == "QotaFolio holds twenty accounts. Remove one before you add another.")
    }

    @Test("A rename is trimmed and kept, and an empty name or the same name writes nothing")
    func rename() async throws {
        let (catalog, recorder, codes, _) = try await twoAccounts()
        let work = catalog.accounts[0].id
        catalog.rename(work, to: "   ")
        catalog.rename(work, to: " Work ")
        await catalog.drainPendingCommits()
        #expect(codes.written == 0)
        catalog.rename(work, to: "  Office ")
        await catalog.drainPendingCommits()
        #expect(codes.written == 1)
        #expect(try await stored(recorder) == ["0 Office", "1 Home"])
    }

    @Test("A reorder is an exact permutation of the list, renumbered from 0, and anything else writes nothing")
    func reorder() async throws {
        let (catalog, recorder, codes, _) = try await twoAccounts()
        let (work, home) = (catalog.accounts[0].id, catalog.accounts[1].id)
        let stranger = QotaFolioModel.AccountID(rawValue: UUID())
        for refused in [[work, work], [home], [home, work, stranger], [home, stranger], [work, home]] { catalog.reorder(refused) }
        await catalog.drainPendingCommits()
        #expect(codes.written == 0)
        catalog.reorder([home, work])
        await catalog.drainPendingCommits()
        #expect(catalog.accounts.map(\.displayOrder) == [0, 1] && catalog.accounts.map(\.id) == [home, work])
        #expect(try await stored(recorder) == ["0 Home", "1 Work"])
    }

    @Test("A provider identity the row holds already writes nothing, and a new one is kept")
    func providerIdentity() async throws {
        let (catalog, recorder, codes, _) = try await twoAccounts()
        let work = catalog.accounts[0].id
        let identity = ProviderAccountIdentity(accountKey: "acct-1", organizationKey: "org-1", emailAddress: nil)
        catalog.recordProviderIdentity(identity, inDoubt: false, for: work)
        catalog.recordProviderIdentity(identity, inDoubt: false, for: work)
        await catalog.drainPendingCommits()
        #expect(codes.written == 1)
        guard case .held(let accounts) = try await recorder.accounts() else { throw StoredAccounts.Refused(description: "not held") }
        #expect(accounts[0].identity == Kit.Account.ProviderIdentity(accountKey: "acct-1", organizationKey: "org-1", emailAddress: nil))
    }

    @Test("The vault's report is kept before it returns, and a refusal of an older sign-in is dropped")
    func vaultReports() async throws {
        let (catalog, recorder, _, _) = try await twoAccounts()
        let home = catalog.accounts[1].id
        let newer = CredentialRevision(rawValue: UUID())
        await catalog.recordConnected(home, revision: newer)
        await catalog.recordNeedsReauthentication(home, failedRevision: revision, refusal: nil)
        #expect(catalog.accounts[1].authorizationState == .connected)
        await catalog.recordNeedsReauthentication(home, failedRevision: newer, refusal: nil)
        guard case .held(let accounts) = try await recorder.accounts() else { throw StoredAccounts.Refused(description: "not held") }
        #expect(accounts[1].status == .needsSignIn(failedRevision: newer.rawValue.uuidString))
    }

    @Test("The provider's words on a refusal stay with the account until it signs in again, and a refusal of an older sign-in leaves them")
    func refusalReason() async throws {
        let (catalog, _, _, _) = try await twoAccounts()
        let home = catalog.accounts[1].id
        let older = CredentialRevision(rawValue: UUID())
        let refused = OAuthRefusal(error: "invalid_grant", description: "Refresh token not found or invalid")
        await catalog.recordNeedsReauthentication(home, failedRevision: revision, refusal: refused)
        #expect(catalog.reason(of: home) == "Refresh token not found or invalid")

        await catalog.recordConnected(home, revision: revision)
        await catalog.recordNeedsReauthentication(home, failedRevision: older, refusal: OAuthRefusal(error: "invalid_grant", description: "Older"))
        #expect(catalog.reason(of: home) == nil)

        await catalog.recordNeedsReauthentication(home, failedRevision: revision, refusal: refused)
        catalog.markConnected(home, revision: CredentialRevision(rawValue: UUID()))
        #expect(catalog.reason(of: home) == nil)
    }

    @Test("A write that fails puts memory back to what the store holds, and the list takes no more changes")
    func failedWrite() async throws {
        let (catalog, recorder, _, file) = try await twoAccounts()
        let (work, home) = (catalog.accounts[0].id, catalog.accounts[1].id)
        try recorder.close()
        catalog.rename(work, to: "Office")
        catalog.remove(home)
        #expect(catalog.accounts.map(\.name) == ["Office"])
        await catalog.drainPendingCommits()
        #expect(catalog.loadState == .unreadable)
        #expect(catalog.accounts.map(\.name) == ["Work", "Home"])
        #expect(throws: AccountCatalogError.self) { try catalog.reserveAddSlot(name: "More", provider: .openai) }
        catalog.rename(work, to: "Office")
        #expect(catalog.accounts.map(\.name) == ["Work", "Home"])
        #expect(try await stored(try Recorder(file: file)) == ["0 Work", "1 Home"])
    }
}
