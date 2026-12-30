import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// What a removal leaves: no row and no sign-in on this Mac, and at the provider a grant that is ended, or not when it may be
/// a grant of an account that stays. Each case is worked out by hand from the rule at `ProviderIdentityEnrollment.mayBeListed`.
@MainActor
@Suite("Removing an account")
struct AccountRemovalTests {
    static let (work, home) = (SignInBench.work, SignInBench.home)
    nonisolated static let (workIdentity, consulting, other) = (ReconnectRuleTests.work, ReconnectRuleTests.workElsewhere, ReconnectRuleTests.other)

    /// What the list knows of whose an account is, and whether that is in doubt.
    nonisolated struct Known: Sendable {
        var identity: Account.ProviderIdentity?
        var inDoubt = false
        var provider = Provider.anthropic
    }

    /// Work is removed, and Home stays when the case has one.
    nonisolated struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let removed: Known
        var stays: Known?
        let isEnded: Bool
    }

    nonisolated static let cases = [
        Case(testDescription: "the only account", removed: Known(identity: workIdentity), isEnded: true),
        Case(testDescription: "the only account, whose provider never said whose it is", removed: Known(), isEnded: true),
        Case(testDescription: "the only account, in doubt", removed: Known(identity: workIdentity, inDoubt: true), isEnded: true),
        Case(testDescription: "beside an account of another provider that nobody knows", removed: Known(identity: workIdentity),
             stays: Known(provider: .openai), isEnded: true),
        Case(testDescription: "one of two different accounts", removed: Known(identity: workIdentity), stays: Known(identity: other), isEnded: true),
        Case(testDescription: "one of two organizations of one account", removed: Known(identity: workIdentity),
             stays: Known(identity: consulting), isEnded: false),
        Case(testDescription: "beside an account whose provider never said whose it is", removed: Known(identity: workIdentity),
             stays: Known(), isEnded: false),
        Case(testDescription: "beside an account in doubt", removed: Known(identity: workIdentity),
             stays: Known(identity: other, inDoubt: true), isEnded: false),
        Case(testDescription: "one whose provider never said whose it is, beside a known one", removed: Known(),
             stays: Known(identity: other), isEnded: false),
        Case(testDescription: "one in doubt, beside a known one", removed: Known(identity: workIdentity, inDoubt: true),
             stays: Known(identity: other), isEnded: false),
    ]

    @Test("A removed account's grant is ended at the provider, unless it may be a grant of an account that stays", arguments: cases)
    func theGrant(_ expected: Case) async throws {
        func account(_ id: AccountID, _ name: String, _ known: Known, order: Int) -> Account {
            Account(id: id, provider: known.provider, name: name, order: order, status: .connected, identity: known.identity,
                    identityInDoubt: known.inDoubt)
        }
        let stays = expected.stays.map { account(Self.home, "Home", $0, order: 1) }
        let home = SeededSignIn(account: Self.home, revision: Bench.second, receivedAt: Polls.moment - 3_600, provider: stays?.provider ?? .anthropic,
                                access: "access-home", refresh: "refresh-home", expiresAt: Polls.moment + 25_200,
                                providerAccount: stays?.provider == .openai ? "acct-home" : nil)
        let bench = try await SignInBench(holding: [account(Self.work, "Work", expected.removed, order: 0)] + (stays.map { [$0] } ?? []),
                                          signIns: [CutShortSignInTests.workSignIn] + (stays == nil ? [] : [home]))
        #expect(bench.coordinator.removeAccount(Self.work) == nil)
        await bench.settled()
        #expect(bench.catalog.accounts.map(\.name) == (stays == nil ? [] : ["Home"]))
        #expect(bench.kept == bench.named)
        #expect(await bench.ended() == (expected.isEnded ? ["claude-refresh-1"] : []))
        await bench.quit()
    }

    /// The row goes at once, and the sign-in stays behind it until the Keychain answers. The quit asks it once more.
    @Test("An account removed while the Keychain refuses to delete its sign-in has none on this Mac after the quit")
    func theKeychainRefusesTheDelete() async throws {
        let bench = try await SigningInTests.holdingWork()
        bench.mac.items.refuse([.delete])
        #expect(bench.coordinator.removeAccount(Self.work) == nil)
        await bench.settled()
        #expect(bench.catalog.accounts == [] && bench.kept == [Bench.item(Self.work)])
        bench.mac.items.refuse([])
        await bench.quit()
        #expect(bench.kept == [])
        #expect(try await bench.onDisk().accounts == [])
    }
}
