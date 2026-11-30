import Foundation
import Kit
import OSLog
import QotaFolioCore
import Synchronization
import Testing

/// What every test of the Collector's asking stands on: one moment, an account of each provider with
/// its sign-in, and the engine on its real edges but the network and the clock. The vault is the real
/// one, on the item store in memory; the transport is the endpoint guard over servers the test scripts;
/// every settled poll goes into a store in a temporary folder through the Collector's own record.
/// Nothing here reaches the login Keychain, the network or the home folder.
enum Polls {
    /// Mon 30 Nov 2026 12:00 UTC: 1,796,040,000 seconds after 1970 began.
    static let moment = Date(timeIntervalSince1970: 1_796_040_000)

    static let claude = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!)
    static let codex = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000A2")!)
    static let revision = CredentialRevision(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000B1")!)

    /// Each account's sign-in, received an hour ago, its access token good for another seven hours.
    static let signIns = [
        SeededSignIn(account: claude, revision: revision, receivedAt: moment - 3_600,
                     tokens: .anthropic(access: "claude-access-1", refresh: "claude-refresh-1", expiresAt: moment + 25_200)),
        SeededSignIn(account: codex, revision: revision, receivedAt: moment - 3_600,
                     tokens: .openai(access: "codex-access-1", refresh: "codex-refresh-1", account: "codex-workspace-1", expiresAt: moment + 25_200)),
    ]

    static func config(_ id: QotaFolioModel.AccountID) -> AccountConfig {
        AccountConfig(id: id, name: id == claude ? "Work" : "Home", provider: id == claude ? .anthropic : .openai,
                      credentialReference: CredentialReference(accountID: id), displayOrder: id == claude ? 0 : 1,
                      authorizationState: .connected)
    }

    /// The engine on the servers given, with the test's clock, for the two accounts and their sign-ins,
    /// recording into a store of its own, which the desk removes once it has read it.
    @MainActor
    static func engine(_ servers: Servers) async throws -> (engine: UsagePollingEngine, desk: Desk) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "collector-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try await engine(on: servers, clock: servers.clock, itemStore: InMemoryItemStore(seeding: signIns),
                                accounts: [config(claude), config(codex)], store: folder.appending(path: "history.sqlite"), owned: true)
    }

    /// The engine as the app builds it, for the app at 1.4.0: the vault on the item store given, both under
    /// the endpoint guard over the transport given, and each poll's reports to a desk that records them in
    /// the store given. A store the desk owns, it removes with its folder once it has read it.
    @MainActor
    static func engine(on transport: any CancellableHTTPTransport, clock: StandingClock, itemStore: InMemoryItemStore,
                       accounts: [AccountConfig], store: URL, owned: Bool = false) async throws -> (engine: UsagePollingEngine, desk: Desk) {
        let desk = try await Desk(store: store, owned: owned, now: { clock.wallNow() })
        let network = ProviderEndpointGuard(underlying: transport, log: Unheard())
        let vault = QotaFolioTokenVault(
            itemStore: itemStore,
            refreshDecoders: [.anthropic: AnthropicRefreshResponseDecoder(), .openai: OpenAIRefreshResponseDecoder()],
            transport: network, now: { clock.wallNow() }, sink: desk, log: nil, revokers: [:])
        let engine = UsagePollingEngine(clock: clock, vault: vault, transport: network, appVersion: "1.4.0")
        await engine.attach(desk)
        await engine.upsert(accounts, epochs: Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, 1) }))
        return (engine, desk)
    }
}

/// A poll clock that stands where the test puts it, so every time a test reads is the moment and what
/// the servers moved it by. A wait on it, such as a flight's ceiling, ends only when it is cancelled.
final class StandingClock: PollClock {
    private let elapsed = Mutex(Duration.zero)
    let start: Date

    init(at start: Date) {
        self.start = start
    }

    func advance(by duration: Duration) {
        elapsed.withLock { $0 += duration }
    }

    func now() -> PollInstant { PollInstant(rawValue: elapsed.withLock { $0 }) }
    func wallNow() -> Date { wallDate(for: now()) }
    func wallDate(for instant: PollInstant) -> Date { start.addingTimeInterval(instant.rawValue.timeIntervalValue) }
    func duration(from start: PollInstant, to end: PollInstant) -> Duration { PollingPolicy.saturatingDuration(from: start, to: end) }
    func adding(_ duration: Duration, to instant: PollInstant) -> PollInstant { PollingPolicy.saturatingAdding(duration, to: instant) }

    func sleep(until deadline: PollInstant, tolerance: Duration?) async throws {
        guard deadline > now() else { return }
        try await Task.sleep(for: .seconds(31_536_000))
    }
}

/// The providers' servers as a test scripts them. Each endpoint answers its requests with its answers in
/// order, and with its last answer again for every request after them; an endpoint with no answer
/// cannot be reached. Each request is kept as it came, with the most bytes it would take, and each
/// answer takes two seconds of the clock.
final class Servers: CancellableHTTPTransport {
    struct Answer: Sendable {
        let status: Int
        var headers: [String: String] = [:]
        let body: Data

        init(_ status: Int, headers: [String: String] = [:], _ body: String) {
            (self.status, self.headers, self.body) = (status, headers, Data(body.utf8))
        }
    }

    struct Sent: Sendable {
        let request: URLRequest
        let mostBytes: Int
    }

    let clock = StandingClock(at: Polls.moment)
    static let takes: Duration = .seconds(2)
    private let state: Mutex<(answers: [ProviderTransportEndpoint: [Answer]], sent: [Sent])>

    init(_ answers: [ProviderTransportEndpoint: [Answer]]) {
        state = Mutex((answers, []))
    }

    /// Every request so far, in the order it came.
    var sent: [Sent] { state.withLock { $0.sent } }

    /// The requests so far to one endpoint.
    func sent(to endpoint: ProviderTransportEndpoint) -> [URLRequest] {
        sent.map(\.request).filter { ProviderEndpointPolicy.permits($0, endpoint: endpoint) }
    }

    func start(_ request: URLRequest, maxResponseBytes: Int) -> CancellableHTTPRequest {
        let answer = state.withLock { state -> Answer? in
            state.sent.append(Sent(request: request, mostBytes: maxResponseBytes))
            guard let endpoint = ProviderEndpointPolicy.permittedEndpoint(for: request),
                  let answers = state.answers[endpoint], let first = answers.first else { return nil }
            if answers.count > 1 { state.answers[endpoint] = Array(answers.dropFirst()) }
            return first
        }
        clock.advance(by: Self.takes)
        guard let answer, let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers)
        else {
            return CancellableHTTPRequest(terminal: .failure(.transport(underlying: URLError(.cannotConnectToHost))))
        }
        return CancellableHTTPRequest(terminal: .response(answer.body, response))
    }
}

/// The store's side of the engine, as a test needs it: every report in the order it came, and each
/// settled poll recorded through the Collector's own record, into a store in a folder of the desk's own.
/// It is the vault's catalog too, which hears what the vault tells it and keeps none of it.
@MainActor
final class Desk: PollReporting, AccountAuthorizationStateSink {
    private(set) var reports: [PollReport] = []
    private let store: URL
    private let owned: Bool
    private let record: UsageRecord

    init(store: URL, owned: Bool, now: @escaping @Sendable () -> Date) async throws {
        (self.store, self.owned) = (store, owned)
        record = try await UsageRecord.open(Recorder(file: store), now: now, log: Logger(subsystem: "net.c2coast.QotaFolio.tests", category: "collector"))
    }

    func receive(_ report: PollReport) {
        reports.append(report)
        record.record(report)
    }

    func manualParticipantSettled(_ id: QotaFolioModel.AccountID, cycle: UInt64) {}
    func recordConnected(_ id: QotaFolioModel.AccountID, revision: CredentialRevision) async {}
    func recordNeedsReauthentication(_ id: QotaFolioModel.AccountID, failedRevision: CredentialRevision?) async {}

    /// The store once every write so far is in, opened to read only. Nothing is recorded after it.
    func kept() async throws -> Recorder {
        await record.close()
        return try Recorder(readingOnly: store)
    }

    /// Every asking the store kept, with its answer, once every write so far is in.
    func answered() async throws -> [(asking: Asking, answer: Data)] {
        let recorder = try await kept()
        defer {
            try? recorder.close()
            if owned { try? FileManager.default.removeItem(at: store.deletingLastPathComponent()) }
        }
        return try await recorder.answered()
    }
}

/// A log that hears what the endpoint guard tells it, and keeps none of it.
nonisolated struct Unheard: RedactingLog {
    func emit(_ event: DiagEvent) {}
}

/// The endpoints the tests send to and script, found in the providers' own data by the name a recording gives
/// them. A name no provider's folder holds stops the test that reads it.
nonisolated extension ProviderTransportEndpoint {
    static let anthropicUsage = endpoint("anthropic.usage")
    static let anthropicToken = endpoint("anthropic.token")
    static let openAIUsage = endpoint("openai.usage")

    private static func endpoint(_ name: String) -> ProviderTransportEndpoint {
        guard let endpoint = named(name) else { preconditionFailure("no provider's folder names the endpoint \(name)") }
        return endpoint
    }
}
