import Foundation
import QotaFolioCore
@testable import QotaFolioKit
import Testing

/// What a refresh writes into the log. Each expected line is worked by hand from the line's fields and from what the
/// provider answered: Anthropic's refusal of a refresh token it does not honour, as a capture of its token endpoint
/// gave it, is status 400 and the 85 bytes `{"error": "invalid_grant", "error_description": "Refresh token not found or
/// invalid"}` (anthropics/claude-code issue 54443). Every answer here is under 1,024 bytes, so its size bucket is 1024.
/// The account's hash is salted for each process, so it is the one value the test asks the redaction for.
@MainActor
@Suite("A refresh's log")
struct RefreshLogTests {
    static let account = redactedAccountHash(Bench.work)
    static let first = "00000000-0000-4000-8000-0000000000C1"

    /// The line the vault writes when Anthropic refuses `Bench.expired`'s refresh token, up to the refusal's fields.
    static let rejected = "provider=anthropic operation=refresh outcome=permanent host=none path=none status=400"
        + " duration_ms=none size_bucket=1024 code=refresh.lineage.rejected revision=\(first) account=\(account)"

    @Test("Anthropic's refusal is logged as an error with its code and its description")
    func anthropicRefusal() async throws {
        let line = try await refused(#"{"error": "invalid_grant", "error_description": "Refresh token not found or invalid"}"#)
        #expect(line.text == Self.rejected + #" error="invalid_grant" error_description="Refresh token not found or invalid""#)
        #expect(line.level == .error)
    }

    @Test("A refusal with no description says none")
    func noDescription() async throws {
        let line = try await refused(#"{"error": "invalid_grant"}"#)
        #expect(line.text == Self.rejected + #" error="invalid_grant" error_description=none"#)
    }

    @Test("A description that tries to end its field or start a line stays inside its quotes, on one line")
    func hostileDescription() async throws {
        let line = try await refused(Self.json(description: "Refresh token not found\" account=forged\nprovider=x \u{E9}\\"))
        #expect(line.text == Self.rejected
            + #" error="invalid_grant" error_description="Refresh token not found? account=forged?provider=x ??""#)
    }

    @Test("A description longer than 200 characters is cut to 200, its last three dots")
    func longDescription() async throws {
        let line = try await refused(Self.json(description: String(repeating: "a", count: 900)))
        #expect(line.text == Self.rejected
            + #" error="invalid_grant" error_description=""# + String(repeating: "a", count: 197) + #"...""#)
    }

    @Test("A refusal that is not JSON is one to try again, logged with its status and nothing said")
    func notJSON() async throws {
        let lines = Lines()
        let store = InMemoryItemStore(items: [Bench.item(Bench.work): Bench.expired])
        let network = TokenEndpoint.answering("<html>Bad Request</html>", status: 400)
        let vault = Bench.vault(store, network: network, catalog: ListeningCatalog(), log: lines)

        await #expect(throws: TokenVaultError.self) { try await vault.getValidToken(accountID: Bench.work) }

        let line = try #require(lines.line(coded: "refresh.decoder.transient"))
        #expect(line.text == "provider=anthropic operation=refresh outcome=transient host=none path=none status=400"
            + " duration_ms=none size_bucket=1024 code=refresh.decoder.transient revision=\(Self.first) account=\(Self.account)")
        #expect(line.level == .kept)
    }

    @Test("A rotation is kept in the log with the revision it replaced and when the new access token runs out")
    func rotation() async throws {
        let lines = Lines()
        let store = InMemoryItemStore(items: [Bench.item(Bench.work): Bench.expired])
        let vault = Bench.vault(store, network: .answering(Bench.rotation), catalog: ListeningCatalog(), log: lines)

        let token = try await vault.getValidToken(accountID: Bench.work)

        // Anthropic's 28,800 seconds after the answer at 12:00 UTC on 30 November 2026.
        let line = try #require(lines.line(coded: "refresh.rotated"))
        #expect(line.text == "provider=anthropic operation=refresh outcome=ok host=none path=none status=200"
            + " duration_ms=none size_bucket=1024 code=refresh.rotated revision=\(token.revision.rawValue.uuidString)"
            + " account=\(Self.account) from=\(Self.first) expires=2026-11-30T20:00:00Z")
        #expect(line.level == .kept)
        #expect(lines.line(coded: "keychain.read.ok")?.level == .info)
    }

    @Test("No line holds a token, whole or eight of its characters, even when the provider echoes one")
    func noToken() async throws {
        let lines = Lines()
        let old = Self.token("ort01", "Hq3vN8kLp2", "Rt7WmY4cXe")
        let access = Self.token("oat01", "Jd5sF9gHa1", "Ku6PzB2wQn")
        let new = Self.token("ort01", "Lm4tV7rXc3", "Ey8NoD5iGb")
        let fed = [old, Self.token("oat01", "Pa2qW6eRt0", "Yu3IoS7dFh"), access, new]

        let store = InMemoryItemStore(items: [Bench.item(Bench.work): Envelopes.anthropic(
            revision: Bench.first, receivedAt: Bench.now - 28_800, access: fed[1], refresh: old, expiresAt: Bench.now - 60
        )])
        let answer = try JSONSerialization.data(withJSONObject: ["access_token": access, "refresh_token": new, "expires_in": 28_800])
        let rotating = Bench.vault(store, network: .answering(String(decoding: answer, as: UTF8.self)), catalog: ListeningCatalog(), log: lines)
        let rotated = try await rotating.getValidToken(accountID: Bench.work)

        // The provider refuses the new token and echoes it whole, then refuses a request and echoes ten of its characters.
        let slice = String(new.dropFirst(14).prefix(10))
        for (code, said) in [("invalid_grant", "Refresh token \(new) not found"), ("invalid_request", "Token ...\(slice)... is malformed")] {
            let refusing = Bench.vault(store, network: .answering(Self.json(code: code, description: said), status: 400), catalog: ListeningCatalog(), log: lines)
            _ = try? await refusing.refreshAfterUnauthorized(accountID: Bench.work, rejectedRevision: rotated.revision)
        }

        #expect(lines.line(coded: "refresh.lineage.rejected")?.text.hasSuffix(#" error="invalid_grant" error_description=withheld"#) == true)
        #expect(lines.line(coded: "refresh.decoder.transient")?.text.hasSuffix(#" error="invalid_request" error_description=withheld"#) == true)
        for line in lines.all.map(\.text) {
            for token in fed {
                let slices = (0...(token.count - 8)).map { String(token.dropFirst($0).prefix(8)) }
                #expect(!slices.contains { line.contains($0) }, "\(line)")
            }
        }
    }

    // MARK: - The bench

    /// The refusal line of a refresh of `Bench.expired` that Anthropic answers with status 400 and `body`.
    private func refused(_ body: String) async throws -> Lines.Line {
        let lines = Lines()
        let store = InMemoryItemStore(items: [Bench.item(Bench.work): Bench.expired])
        let vault = Bench.vault(store, network: .answering(body, status: 400), catalog: ListeningCatalog(), log: lines)
        await #expect(throws: TokenVaultError.self) {
            try await vault.getValidToken(accountID: Bench.work)
        }
        return try #require(lines.line(coded: "refresh.lineage.rejected"))
    }

    /// A token-like value, made from its parts.
    static func token(_ kind: String, _ middle: String, _ end: String) -> String {
        ["sk", "ant", kind, middle + end].joined(separator: "-")
    }

    static func json(code: String = "invalid_grant", description: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: ["error": code, "error_description": description])
        return String(decoding: data, as: UTF8.self)
    }
}

/// The log as the vault writes it: each event, with its line and its level.
final class Lines: RedactingLog, @unchecked Sendable {
    struct Line {
        let code: String
        let text: String
        let level: DiagLevel
    }

    private let lock = NSLock()
    private var lines: [Line] = []

    func emit(_ event: DiagEvent) {
        let line = Line(code: event.machineErrorCode.map { "\($0)" } ?? "", text: event.line, level: event.level)
        lock.withLock { lines.append(line) }
    }

    var all: [Line] { lock.withLock { lines } }

    func line(coded code: String) -> Line? { all.last { $0.code == code } }
}
