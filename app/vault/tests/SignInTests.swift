import Foundation
@testable import QotaFolioKit
import Testing

/// Storing a new sign-in, as the add flow and a reconnect see it. The item a sign-in lands in is named
/// by hand from the format, `account/` and the account's id in capitals, and what it holds is the
/// sign-in's tokens under the revision the receipt names, received at the moment the vault was asked.
@MainActor
@Suite("Storing a sign-in")
struct SignInTests {
    let tokens = OAuthTokenSet(
        provider: .anthropic, accessToken: SecretString("access-1"), refreshToken: SecretString("refresh-1"),
        expiresAt: Bench.now + 28_800, account: nil
    )

    @Test("A new account's sign-in is kept under its own item, and handed out with no request")
    func add() async throws {
        let store = InMemoryItemStore()
        let network = TokenEndpoint.silent()
        let vault = Bench.vault(store, network: network, catalog: ListeningCatalog())
        let phases = Phases()

        let receipt = try await vault.performStore(
            CredentialStoreRequest(accountID: Bench.work, provider: .anthropic, purpose: .add),
            using: FinishedSignIn(provider: .anthropic, tokens: tokens),
            report: { phases.heard.append($0) }
        )

        #expect(receipt.accountID == Bench.work && receipt.provider == .anthropic)
        #expect(phases.heard == [.storing])
        #expect(Set(store.items.keys) == [Bench.item(Bench.work)])
        let kept = try StoredTokenCoder.decode(try #require(store.items[Bench.item(Bench.work)]))
        #expect(kept == StoredTokenEnvelope(
            revision: receipt.revision, receivedAt: Bench.now, provider: .anthropic,
            accessToken: SecretString("access-1"), refreshToken: SecretString("refresh-1"),
            expiresAt: Bench.now + 28_800, account: nil
        ))

        let token = try await vault.getValidToken(accountID: Bench.work)
        #expect(Bench.access(token) == "access-1" && token.revision == receipt.revision)
        #expect(network.sent.isEmpty)
    }

    @Test("A reconnect replaces the account's sign-in under a new revision")
    func reconnect() async throws {
        let store = InMemoryItemStore(items: [Bench.item(Bench.work): Bench.expired])
        let vault = Bench.vault(store, catalog: ListeningCatalog())

        let receipt = try await vault.performStore(
            CredentialStoreRequest(accountID: Bench.work, provider: .anthropic, purpose: .reauthenticate),
            using: FinishedSignIn(provider: .anthropic, tokens: tokens),
            report: { _ in }
        )

        #expect(receipt.revision != Bench.first)
        let kept = try StoredTokenCoder.decode(try #require(store.items[Bench.item(Bench.work)]))
        #expect(kept.revision == receipt.revision)
        #expect(kept == StoredTokenEnvelope(
            revision: receipt.revision, receivedAt: Bench.now, provider: .anthropic, accessToken: SecretString("access-1"),
            refreshToken: SecretString("refresh-1"), expiresAt: Bench.now + 28_800, account: nil
        ))
    }

    @Test("A sign-in with an empty token is refused, and nothing is kept")
    func emptyToken() async throws {
        let store = InMemoryItemStore()
        let vault = Bench.vault(store, catalog: ListeningCatalog())
        let empty = OAuthTokenSet(
            provider: .anthropic, accessToken: SecretString(""), refreshToken: SecretString("refresh-1"),
            expiresAt: Bench.now + 28_800, account: nil
        )

        await #expect(throws: VaultCommitError.invalidTokenSet) {
            try await vault.performStore(
                CredentialStoreRequest(accountID: Bench.work, provider: .anthropic, purpose: .add),
                using: FinishedSignIn(provider: .anthropic, tokens: empty),
                report: { _ in }
            )
        }
        #expect(store.items.isEmpty)
    }

    /// The step that admits a sign-in has answered yes, and the write has not begun.
    @Test("A cancellation as the sign-in is admitted stops the write, and the grant is ended when the caller lets it end",
          arguments: [true, false])
    func cancelledAsItIsAdmitted(ends: Bool) async throws {
        let store = InMemoryItemStore(items: [Bench.item(Bench.work): Bench.expired])
        let revocations = Revocations()
        let vault = Bench.vault(store, catalog: ListeningCatalog(), revokers: [.anthropic: revocations])
        let attempt = Task {
            try await vault.performStore(
                CredentialStoreRequest(accountID: Bench.work, provider: .anthropic, purpose: .reauthenticate),
                using: FinishedSignIn(provider: .anthropic, tokens: tokens),
                report: { _ in },
                admit: { _ in withUnsafeCurrentTask { $0?.cancel() } },
                endsWhatIsNotKept: { ends }
            )
        }
        await #expect(throws: CancellationError.self) { try await attempt.value }
        await vault.awaitEndings()
        #expect(store.items == [Bench.item(Bench.work): Bench.expired])
        #expect(await revocations.revoked == (ends ? ["refresh-1"] : []))
    }

    @Test("A sign-in that reaches another provider than the account's is refused, and nothing is kept")
    func otherProvider() async throws {
        let store = InMemoryItemStore()
        let vault = Bench.vault(store, catalog: ListeningCatalog())

        let error = await #expect(throws: TokenVaultError.self) {
            try await vault.performStore(
                CredentialStoreRequest(accountID: Bench.work, provider: .openai, purpose: .add),
                using: FinishedSignIn(provider: .openai, tokens: tokens),
                report: { _ in }
            )
        }
        guard case .providerMismatch? = error else { Issue.record("\(String(describing: error))"); return }
        #expect(store.items.isEmpty)
    }
}

/// The phases a sign-in reported, in order.
@MainActor
final class Phases {
    var heard: [AccountFlowPhase] = []
}
