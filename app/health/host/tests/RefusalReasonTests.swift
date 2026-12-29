import Foundation
import Health
import Kit
import QotaFolioCore
@testable import QotaFolioKit
import Store
import Testing

/// A refused sign-in's reason, from the provider's answer to the account's Health line, through the app's own parts:
/// the vault reads the refusal and withholds what holds part of the token, the catalog keeps the words for the
/// launch, and the host hands them to the line. The answer is Anthropic's refusal of a refresh token it does not
/// honour, as a capture of its token endpoint gave it: status 400 and
/// `{"error": "invalid_grant", "error_description": "Refresh token not found or invalid"}` (anthropics/claude-code
/// issue 54443). Each expected line is written by hand from it.
@MainActor
@Suite("A refused sign-in's reason on its Health line")
struct RefusalReasonTests {
    /// Work, whose sign-in's access token ran out a minute ago, asks for a token while Anthropic answers `body` with
    /// 400. The account's line follows.
    func line(after body: String) async throws -> HealthLine {
        let folder = try LegacyFolder()
        defer { try? FileManager.default.removeItem(at: folder.root) }
        let recorder = try Recorder(file: folder.store)
        try await recorder.setAccounts([StoredAccountsTests.kept(StoredAccountsTests.work, "Work", order: 0)])
        let catalog = AccountCatalog(recorder: recorder)
        await catalog.load()
        let keychain = InMemoryItemStore(items: [Bench.item(Bench.work): Bench.expired])
        let vault = Bench.vault(keychain, network: .answering(body, status: 400), catalog: catalog)

        await #expect(throws: TokenVaultError.self) { try await vault.getValidToken(accountID: Bench.work) }

        let host = HealthHost(
            version: "1.13.0", accounts: { catalog.accounts }, newestReadings: { [] }, refusal: { catalog.reason(of: $0) },
            deckIsOn: { true }, claudeCode: { nil }, updating: { nil }, login: { nil }, panesAreAllowed: { true }, paneNames: ["Accessibility"]
        )
        return try #require(host.lines(weeks: []).first { $0.part == .accounts })
    }

    @Test("The line says what Anthropic said when it refused to renew the sign-in")
    func providersWords() async throws {
        let line = try await line(after: #"{"error": "invalid_grant", "error_description": "Refresh token not found or invalid"}"#)
        #expect(line.says == #"Work needs sign-in. Anthropic would not renew it and said: "Refresh token not found or invalid"."#)
        #expect(line.state == .broken)
        #expect(line.step?.action == .signIn)
    }

    @Test("A description that holds the refresh token is withheld, and the line says only that the account needs sign-in")
    func withheld() async throws {
        let line = try await line(after: #"{"error": "invalid_grant", "error_description": "Refresh token refresh-1 not found or invalid"}"#)
        #expect(line.says == "Work needs sign-in.")
    }

    @Test("A refusal with no description gives the line without a reason")
    func unsaid() async throws {
        let line = try await line(after: #"{"error": "invalid_grant"}"#)
        #expect(line.says == "Work needs sign-in.")
    }
}
