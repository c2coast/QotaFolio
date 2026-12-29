import Foundation
import Kit
import QotaFolioCore
@testable import QotaFolioKit
import QotaFolioModel
import Store
import Testing

/// The reconnect rule as a table, and the mark it leaves on the list. Each verdict is worked by hand
/// from the rule: the history goes only when both identities are known and name two accounts, where
/// the same account is the same account key and the same organization key, the email ignored.
@MainActor
@Suite("The reconnect rule")
struct ReconnectRuleTests {
    nonisolated static let work = ProviderAccountIdentity(accountKey: "acct-work", organizationKey: "org-work", emailAddress: "work@example.com")
    /// The same account, its email changed.
    nonisolated static let workRenamed = ProviderAccountIdentity(accountKey: "acct-work", organizationKey: "org-work", emailAddress: "new@example.com")
    /// The same account in another organization: another set of numbers.
    nonisolated static let workElsewhere = ProviderAccountIdentity(accountKey: "acct-work", organizationKey: "org-other", emailAddress: "work@example.com")
    nonisolated static let other = ProviderAccountIdentity(accountKey: "acct-other", organizationKey: nil, emailAddress: "work@example.com")

    @Test("The verdict on each pair of the identity kept and the identity signed in", arguments: [
        (work, work, Reconnect.keep),
        (work, workRenamed, .keep),
        (work, workElsewhere, .forget),
        (work, other, .forget),
        (work, nil, .doubt),
        (nil, work, .keep),
        (nil, nil, .keep),
    ] as [(ProviderAccountIdentity?, ProviderAccountIdentity?, Reconnect)])
    func verdict(kept: ProviderAccountIdentity?, signedIn: ProviderAccountIdentity?, expected: Reconnect) {
        #expect(Reconnect(kept: kept, signedIn: signedIn) == expected)
    }

    @Test("An identity in doubt outlasts a relaunch, and the backfill's list holds it beside the accounts with no identity")
    func theMarkIsKept() async throws {
        let file = try LegacyFolder().store
        let recorder = try Recorder(file: file)
        try await recorder.setAccounts([
            StoredAccountsTests.kept(StoredAccountsTests.work, "Work", order: 0),
            StoredAccountsTests.kept(StoredAccountsTests.home, "Home", order: 1),
        ])
        let catalog = AccountCatalog(recorder: recorder)
        await catalog.load()
        let (work, home) = (catalog.accounts[0].id, catalog.accounts[1].id)
        catalog.recordProviderIdentity(Self.work, inDoubt: false, for: work)
        catalog.recordProviderIdentity(Self.other, inDoubt: false, for: home)
        catalog.recordProviderIdentity(Self.work, inDoubt: true, for: work)
        await catalog.drainPendingCommits()
        try recorder.close()

        let relaunched = AccountCatalog(recorder: try Recorder(file: file))
        await relaunched.load()
        #expect(relaunched.accounts.map(\.identityInDoubt) == [true, false])
        #expect(relaunched.accounts.map(\.providerIdentity) == [Self.work, Self.other])
        #expect(ProviderIdentityEnrollment.awaitingIdentity(in: relaunched.accounts).map(\.id) == [work])

        relaunched.recordProviderIdentity(nil, inDoubt: false, for: home)
        #expect(ProviderIdentityEnrollment.awaitingIdentity(in: relaunched.accounts).map(\.id) == [work, home])
    }
}
