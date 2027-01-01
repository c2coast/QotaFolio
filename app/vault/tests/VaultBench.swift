import Foundation
import Kit
@testable import QotaFolioKit

/// What every test of the vault stands on: one moment, the accounts and revisions it names, the
/// sign-ins' items written by hand, and the vault's edges made for the test. Nothing here reaches
/// the login Keychain or the network.
enum Bench {
    /// 30 November 2026, 12:00 UTC: 9,464 days and 12 hours after 1 January 2001.
    static let now = Date(timeIntervalSinceReferenceDate: 817_732_800)

    static let work = AccountID("00000000-0000-4000-8000-00000000000A")
    static let home = AccountID("00000000-0000-4000-8000-00000000000B")
    static let gone = AccountID("00000000-0000-4000-8000-00000000000C")
    static let spare = AccountID("00000000-0000-4000-8000-00000000000D")

    static let first = CredentialRevision(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000C1")!)
    static let second = CredentialRevision(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000C2")!)

    /// The item a sign-in of `account` is kept under, spelled as the format spells it.
    static func item(_ account: AccountID) -> CredentialReference {
        CredentialReference(rawValue: "account/\(account.rawValue)")
    }

    /// An Anthropic sign-in received eight hours ago, whose access token ran out a minute ago.
    static let expired = Envelopes.anthropic(
        revision: first, receivedAt: now - 28_800, access: "access-1", refresh: "refresh-1", expiresAt: now - 60
    )

    /// The same sign-in an hour before its access token runs out, well before its refresh deadline.
    static let fresh = Envelopes.anthropic(
        revision: first, receivedAt: now - 25_200, access: "access-1", refresh: "refresh-1", expiresAt: now + 3_600
    )

    /// What Anthropic's token endpoint answers a refresh: a new pair, good for eight hours.
    static let rotation = #"{"access_token":"access-2","refresh_token":"refresh-2","expires_in":28800}"#

    static func vault(
        _ store: any CredentialItemStore,
        network: TokenEndpoint = .silent(),
        catalog: any AccountAuthorizationStateSink,
        revokers: [Provider: any GrantRevoking] = [:],
        log: (any RedactingLog)? = nil
    ) -> QotaFolioTokenVault {
        QotaFolioTokenVault(
            itemStore: store,
            transport: network,
            now: { now },
            sink: catalog,
            log: log,
            revokers: revokers
        )
    }

    /// The access token a caller was handed, as text.
    static func access(_ token: ValidAccessToken) -> String {
        text(token.accessToken)
    }

    /// A secret's text, for a test that has to say what was sent.
    static func text(_ secret: SecretString) -> String {
        var text = ""
        secret.withUnsafeRawValue { text = $0 }
        return text
    }
}

/// A sign-in's item as version 1.4.0 writes it, written by hand from the format. The item is a binary
/// property list of one dictionary: `schemaVersion` is 1, `revision` is a dictionary whose `rawValue`
/// is the revision's UUID in capitals, `receivedAt` and each expiry are property-list dates,
/// `provider` and `payloadType` are both the provider's id, and each token is a string under a
/// key of its own. An `openai` sign-in leaves `accessExpiresAt` out when it has none.
enum Envelopes {
    static func anthropic(
        revision: CredentialRevision, receivedAt: Date, access: String, refresh: String, expiresAt: Date
    ) -> Data {
        written([
            "schemaVersion": 1, "revision": ["rawValue": revision.rawValue.uuidString], "receivedAt": receivedAt,
            "provider": "anthropic", "payloadType": "anthropic",
            "accessToken": access, "refreshToken": refresh, "expiresAt": expiresAt,
        ])
    }

    static func openai(
        revision: CredentialRevision, receivedAt: Date, access: String, refresh: String, account: String,
        accessExpiresAt: Date?
    ) -> Data {
        var document: [String: Any] = [
            "schemaVersion": 1, "revision": ["rawValue": revision.rawValue.uuidString], "receivedAt": receivedAt,
            "provider": "openai", "payloadType": "openai",
            "accessToken": access, "refreshToken": refresh, "chatGPTAccountID": account,
        ]
        if let accessExpiresAt { document["accessExpiresAt"] = accessExpiresAt }
        return written(document)
    }

    /// Bytes no envelope ever was, as an item written by another program would be to this one.
    static let garbage = Data("not a sign-in".utf8)

    static func written(_ document: [String: Any]) -> Data {
        try! PropertyListSerialization.data(fromPropertyList: document, format: .binary, options: 0)
    }

    /// An item's bytes as the document they hold, so two writers can be compared by what they say.
    static func document(_ data: Data) throws -> NSDictionary {
        guard let document = try PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return document
    }
}

/// The catalog as the vault reports to it: each authorization it was told of, in order.
@MainActor
final class ListeningCatalog: AccountAuthorizationStateSink {
    enum Heard: Hashable {
        case connected(AccountID, CredentialRevision)
        case needsReauthentication(AccountID, CredentialRevision?)
    }

    private(set) var heard: [Heard] = []

    func recordConnected(_ id: AccountID, revision: CredentialRevision) async {
        heard.append(.connected(id, revision))
    }

    func recordNeedsReauthentication(_ id: AccountID, failedRevision: CredentialRevision?, refusal: OAuthRefusal?) async {
        heard.append(.needsReauthentication(id, failedRevision))
    }
}

/// A provider's token endpoint as the test scripts it: one answer for every request, and each request
/// kept as it was sent. A held endpoint keeps every request waiting until the test releases it.
final class TokenEndpoint: HTTPTransport, @unchecked Sendable {
    private let status: Int
    private let answer: Data
    private let lock = NSLock()
    private var requests: [URLRequest] = []
    private var isHeld: Bool
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(status: Int, answer: String, held: Bool) {
        self.status = status
        self.answer = Data(answer.utf8)
        self.isHeld = held
    }

    /// An endpoint no test expects to be asked: any request it gets is answered with nothing.
    static func silent() -> TokenEndpoint { TokenEndpoint(status: 200, answer: "", held: false) }

    /// An endpoint that answers every request at once.
    static func answering(_ answer: String, status: Int = 200) -> TokenEndpoint {
        TokenEndpoint(status: status, answer: answer, held: false)
    }

    var sent: [URLRequest] { lock.withLock { requests } }

    /// The fields of each request's JSON body.
    var bodies: [[String: String]] {
        sent.map { (try? JSONSerialization.jsonObject(with: $0.httpBody ?? Data())) as? [String: String] ?? [:] }
    }

    func send(_ request: URLRequest, maxResponseBytes: Int) async throws -> (Data, HTTPURLResponse) {
        await withCheckedContinuation { continuation in
            let held = lock.withLock {
                requests.append(request)
                if isHeld { waiting.append(continuation) }
                return isHeld
            }
            if !held { continuation.resume() }
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:])!
        return (answer, response)
    }

    func release() {
        let released = lock.withLock {
            isHeld = false
            defer { waiting = [] }
            return waiting
        }
        released.forEach { $0.resume() }
    }
}

/// A provider that can end a grant: the refresh tokens it was asked to revoke. A request of a cancelled task never
/// reaches it, as the Mac's network sends none.
actor Revocations {
    nonisolated let provider: Provider = .anthropic
    private(set) var revoked: [String] = []
    /// How long the provider takes to answer.
    private let takes: Duration

    init(takes: Duration = .zero) { self.takes = takes }

    func revoke(refreshToken: SecretString) async {
        if takes > .zero { try? await Task.sleep(for: takes) }
        guard !Task.isCancelled else { return }
        revoked.append(Bench.text(refreshToken))
    }
}

extension Revocations: GrantRevoking {}

/// A sign-in that has already happened: it hands over its tokens and reports nothing.
struct FinishedSignIn: OAuthTokenAcquirer {
    let provider: Provider
    let tokens: OAuthTokenSet

    func acquireTokens(report: @MainActor @Sendable @escaping (AccountFlowPhase) -> Void) async throws -> OAuthTokenSet {
        tokens
    }
}

/// The item store in memory, with a count of the reads it answered, so a test can wait until every
/// caller has read without sleeping.
final class CountedReads: CredentialItemStore, @unchecked Sendable {
    let base: InMemoryItemStore
    private let lock = NSLock()
    private var answered = 0
    private var waiting: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    init(_ base: InMemoryItemStore) {
        self.base = base
    }

    /// Returns once the store has answered `count` reads.
    func reads(reach count: Int) async {
        await withCheckedContinuation { continuation in
            let ready = lock.withLock {
                if answered >= count { return true }
                waiting.append((count, continuation))
                return false
            }
            if ready { continuation.resume() }
        }
    }

    func read(_ reference: CredentialReference) throws -> Data? {
        let data = try base.read(reference)
        let ready = lock.withLock {
            answered += 1
            let ready = waiting.filter { $0.count <= answered }
            waiting.removeAll { $0.count <= answered }
            return ready
        }
        ready.forEach { $0.continuation.resume() }
        return data
    }

    func upsert(_ data: Data, for reference: CredentialReference) throws { try base.upsert(data, for: reference) }
    func delete(_ reference: CredentialReference) throws { try base.delete(reference) }
    func deleteAllOwnedItems() throws { try base.deleteAllOwnedItems() }
    func enumerateReferences() throws -> Set<CredentialReference> { try base.enumerateReferences() }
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

/// The phases a sign-in reported, in order.
@MainActor
final class Phases {
    var heard: [AccountFlowPhase] = []
}
