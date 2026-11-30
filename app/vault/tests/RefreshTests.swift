import Foundation
import QotaFolioCore
import Testing

/// A refresh as the polling engine sees it, on the item store in memory and a token endpoint made for
/// the test. Each expected value is worked by hand: a sign-in whose access token ran out a minute ago
/// is past its deadline, five minutes before the expiry, and Anthropic's answer of 28,800 seconds puts
/// the new expiry eight hours after the moment the answer came.
@MainActor
@Suite("A refresh")
struct RefreshTests {
    @Test("A sign-in past its deadline is refreshed with its refresh token, and the new one is kept and reported")
    func refresh() async throws {
        let store = InMemoryItemStore(items: [Bench.item(Bench.work): Bench.expired])
        let network = TokenEndpoint.answering(Bench.rotation)
        let catalog = ListeningCatalog()
        let vault = Bench.vault(store, network: network, catalog: catalog)

        let token = try await vault.getValidToken(accountID: Bench.work)

        let revision = token.revision
        #expect(Bench.access(token) == "access-2")
        #expect(revision != Bench.first)

        let sent = network.sent
        #expect(sent.count == 1)
        #expect(sent.first?.url?.absoluteString == "https://platform.claude.com/v1/oauth/token")
        #expect(sent.first?.httpMethod == "POST")
        #expect(network.bodies.first?["grant_type"] == "refresh_token")
        #expect(network.bodies.first?["refresh_token"] == "refresh-1")

        let kept = try StoredTokenCoder.decode(try #require(store.items[Bench.item(Bench.work)]))
        #expect(kept == StoredTokenEnvelope(
            revision: revision, receivedAt: Bench.now, provider: .anthropic,
            payload: .anthropic(
                accessToken: SecretString("access-2"), refreshToken: SecretString("refresh-2"),
                expiresAt: Bench.now + 28_800
            )
        ))
        #expect(catalog.heard == [.connected(Bench.work, revision)])

        let again = try await vault.getValidToken(accountID: Bench.work)
        #expect(again.revision == revision)
        #expect(network.sent.count == 1)
    }

    @Test("A sign-in before its deadline is handed out as it is, with no request")
    func noRefreshBeforeTheDeadline() async throws {
        let network = TokenEndpoint.answering(Bench.rotation)
        let catalog = ListeningCatalog()
        let vault = Bench.vault(InMemoryItemStore(items: [Bench.item(Bench.work): Bench.fresh]), network: network, catalog: catalog)

        let token = try await vault.getValidToken(accountID: Bench.work)

        #expect(Bench.access(token) == "access-1")
        #expect(token.revision == Bench.first)
        #expect(network.sent.isEmpty)
        #expect(catalog.heard.isEmpty)
    }

    @Test("A 401 on the revision the vault holds forces a refresh, and a 401 on an older one gets the current token")
    func afterUnauthorized() async throws {
        let network = TokenEndpoint.answering(Bench.rotation)
        let vault = Bench.vault(InMemoryItemStore(items: [Bench.item(Bench.work): Bench.fresh]), network: network, catalog: ListeningCatalog())

        let current = try await vault.refreshAfterUnauthorized(accountID: Bench.work, rejectedRevision: Bench.second)
        #expect(current.revision == Bench.first)
        #expect(network.sent.isEmpty)

        let rotated = try await vault.refreshAfterUnauthorized(accountID: Bench.work, rejectedRevision: Bench.first)
        #expect(rotated.revision != Bench.first)
        #expect(network.sent.count == 1)
    }

    @Test("Callers that ask at once while the refresh is in the air share one request and one new sign-in")
    func oneRefreshForMany() async throws {
        let store = CountedReads(InMemoryItemStore(items: [Bench.item(Bench.work): Bench.expired]))
        let network = TokenEndpoint(status: 200, answer: Bench.rotation, held: true)
        let catalog = ListeningCatalog()
        let vault = Bench.vault(store, network: network, catalog: catalog)
        let callers = 6

        let asked = Task {
            try await withThrowingTaskGroup(of: ValidAccessToken.self) { group in
                for _ in 0..<callers {
                    group.addTask { try await vault.getValidToken(accountID: Bench.work) }
                }
                var tokens: [ValidAccessToken] = []
                for try await token in group { tokens.append(token) }
                return tokens
            }
        }
        // Each caller reads the item once and finds it past its deadline, and the refresh reads it once
        // before it asks. The endpoint holds that request, so every read lands while it is in the air.
        await store.reads(reach: callers + 1)
        network.release()
        let tokens = try await asked.value

        #expect(tokens.count == callers)
        #expect(Set(tokens.map(\.revision)).count == 1)
        #expect(tokens.map(Bench.access) == Array(repeating: "access-2", count: callers))
        #expect(network.sent.count == 1)
        let revision = try #require(tokens.first).revision
        #expect(catalog.heard == [.connected(Bench.work, revision)])
    }

    @Test("A refresh the provider refuses asks for a new sign-in and keeps the refused one until it comes")
    func refusedLineage() async throws {
        let store = InMemoryItemStore(items: [Bench.item(Bench.work): Bench.expired])
        let network = TokenEndpoint.answering(#"{"error":"invalid_grant"}"#, status: 400)
        let catalog = ListeningCatalog()
        let vault = Bench.vault(store, network: network, catalog: catalog)

        let error = await #expect(throws: TokenVaultError.self) {
            try await vault.getValidToken(accountID: Bench.work)
        }

        guard case .reauthenticationRequired(let failed)? = error else { Issue.record("\(String(describing: error))"); return }
        #expect(failed == Bench.first)
        #expect(catalog.heard == [.needsReauthentication(Bench.work, Bench.first)])
        #expect(store.items[Bench.item(Bench.work)] == Bench.expired)
    }

    @Test("A refresh the provider cannot answer now keeps the sign-in and asks for no new one")
    func unreachable() async throws {
        let store = InMemoryItemStore(items: [Bench.item(Bench.work): Bench.expired])
        let catalog = ListeningCatalog()
        let vault = Bench.vault(store, network: TokenEndpoint.answering("", status: 503), catalog: catalog)

        let error = await #expect(throws: TokenVaultError.self) {
            try await vault.getValidToken(accountID: Bench.work)
        }

        guard case .temporarilyUnavailable? = error else { Issue.record("\(String(describing: error))"); return }
        #expect(catalog.heard.isEmpty)
        #expect(store.items[Bench.item(Bench.work)] == Bench.expired)
    }
}
