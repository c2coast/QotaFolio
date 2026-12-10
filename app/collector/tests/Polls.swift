import Foundation
import Kit
import OSLog
import QotaFolioCore
import Store
import Synchronization
import Testing

/// What every test of the Collector's asking stands on: one moment, an account of each provider with
/// its sign-in, and the store on its real edges but the network, the clock and the Mac. The vault is the real
/// one, on the item store in memory; the transport is the endpoint guard over servers the test scripts;
/// every settled asking goes into a store in a temporary folder through the Collector's own record.
/// Nothing here reaches the login Keychain, the network or the home folder.
enum Polls {
    /// Mon 30 Nov 2026 12:00 UTC: 1,796,040,000 seconds after 1970 began.
    static let moment = Date(timeIntervalSince1970: 1_796_040_000)

    static let claude = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!)
    static let codex = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000A2")!)
    static let revision = CredentialRevision(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000B1")!)

    /// Each account's sign-in, received an hour ago, its access token good for another seven hours.
    static let signIns = [
        SeededSignIn(account: claude, revision: revision, receivedAt: moment - 3_600, provider: .anthropic,
                     access: "claude-access-1", refresh: "claude-refresh-1", expiresAt: moment + 25_200, providerAccount: nil),
        SeededSignIn(account: codex, revision: revision, receivedAt: moment - 3_600, provider: .openai,
                     access: "codex-access-1", refresh: "codex-refresh-1", expiresAt: moment + 25_200, providerAccount: "codex-workspace-1"),
    ]

    static func config(_ id: QotaFolioModel.AccountID) -> AccountConfig {
        AccountConfig(id: id, name: id == claude ? "Work" : "Home", provider: id == claude ? .anthropic : .openai,
                      credentialReference: CredentialReference(accountID: id), displayOrder: id == claude ? 0 : 1,
                      authorizationState: .connected)
    }

    /// The store on the servers given, with their clock, knowing the accounts given and recording into a store of
    /// its own, which the desk removes once it has read it. It is not started: a test asks through the desk, or
    /// starts it. Its displays are dark when the test says so.
    @MainActor
    static func desk(_ servers: Servers, accounts: [QotaFolioModel.AccountID] = [claude, codex], dark: Bool = false) async throws -> Desk {
        let folder = FileManager.default.temporaryDirectory.appending(path: "collector-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "history.sqlite")
        let record = try await UsageRecord.open(Recorder(file: file), now: { servers.clock.wallNow() },
                                                log: Logger(subsystem: "net.c2coast.QotaFolio.tests", category: "collector"))
        let network = ProviderEndpointGuard(underlying: servers, log: Unheard())
        let vault = QotaFolioTokenVault(itemStore: try InMemoryItemStore(seeding: signIns), transport: network,
                                        now: { servers.clock.wallNow() }, sink: Uncatalogued(), log: nil, revokers: [:])
        let store = AccountsStore(
            clock: servers.clock, vault: vault, transport: network, appVersion: "1.4.0", subsystem: "net.c2coast.QotaFolio.tests",
            activityLease: Unleased(), pathMonitorFactory: { StillPath() },
            systemConditions: { PollingSystemConditions(isLowPowerModeEnabled: false, thermalPressure: .nominal) },
            displayVisibilityProbe: { DisplayVisibility(areScreensAsleep: dark, isSessionLocked: false) },
            history: record)
        store.reconcile(accounts: accounts.map(config), reauthenticated: [:])
        return Desk(store: store, file: file)
    }
}

/// A poll clock that stands where the test puts it, so every time a test reads is the moment and what the servers
/// and the test moved it by. A wait on it ends when the clock is moved to its deadline or past it, or when the wait
/// is cancelled.
final class StandingClock: PollClock {
    private struct Sleeper {
        let deadline: PollInstant
        let wake: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var elapsed = Duration.zero
        var sleepers: [UInt64: Sleeper] = [:]
        /// The waits cancelled before they began to wait.
        var cancelled: Set<UInt64> = []
        var waits: UInt64 = 0
    }

    private let state = Mutex(State())
    let start: Date

    init(at start: Date) {
        self.start = start
    }

    func advance(by duration: Duration) {
        let woken = state.withLock { state -> [Sleeper] in
            state.elapsed += duration
            let now = PollInstant(rawValue: state.elapsed)
            let due = state.sleepers.filter { $0.value.deadline <= now }
            for wait in due.keys { state.sleepers[wait] = nil }
            return Array(due.values)
        }
        for sleeper in woken { sleeper.wake.resume() }
    }

    func now() -> PollInstant { PollInstant(rawValue: state.withLock { $0.elapsed }) }
    func wallNow() -> Date { wallDate(for: now()) }
    func wallDate(for instant: PollInstant) -> Date { start.addingTimeInterval(instant.rawValue.timeIntervalValue) }
    func duration(from start: PollInstant, to end: PollInstant) -> Duration { start.duration(to: end) }
    func adding(_ duration: Duration, to instant: PollInstant) -> PollInstant { instant.adding(duration) }

    func sleep(until deadline: PollInstant, tolerance: Duration?) async throws {
        let wait = state.withLock { state in
            state.waits += 1
            return state.waits
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, any Error>) in
                let ended: Result<Void, any Error>? = state.withLock { state in
                    if state.cancelled.remove(wait) != nil { return .failure(CancellationError()) }
                    if deadline <= PollInstant(rawValue: state.elapsed) { return .success(()) }
                    state.sleepers[wait] = Sleeper(deadline: deadline, wake: wake)
                    return nil
                }
                if let ended { wake.resume(with: ended) }
            }
        } onCancel: {
            let sleeper = state.withLock { state -> Sleeper? in
                guard let sleeper = state.sleepers.removeValue(forKey: wait) else {
                    state.cancelled.insert(wait)
                    return nil
                }
                return sleeper
            }
            sleeper?.wake.resume(throwing: CancellationError())
        }
    }
}

/// The providers' servers as a test scripts them. Each endpoint answers its requests with its answers in
/// order, and with its last answer again for every request after them; an endpoint with no answer
/// cannot be reached, and one that holds never answers. Each request is kept as it came, with the most
/// bytes it would take, and each answer takes two seconds of the clock.
final class Servers: CancellableHTTPTransport {
    struct Answer: Sendable {
        let status: Int
        var headers: [String: String] = [:]
        let body: Data
        /// Whether the server never answers, and the request waits until it is cancelled.
        var holds = false

        init(_ status: Int, headers: [String: String] = [:], _ body: String) {
            (self.status, self.headers, self.body) = (status, headers, Data(body.utf8))
        }

        /// A server that takes the request and never answers it.
        static let hold = {
            var answer = Answer(0, "")
            answer.holds = true
            return answer
        }()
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
        if answer?.holds == true {
            return CancellableHTTPRequest {
                try? await Task.sleep(for: .seconds(31_536_000))
                return .cancelled
            }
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

/// The store as a test drives it: an asking for a reason, the account's phase as the panel reads it, and the
/// askings the store kept, read back once every write is in.
@MainActor
final class Desk {
    let store: AccountsStore
    private let file: URL

    init(store: AccountsStore, file: URL) {
        (self.store, self.file) = (store, file)
    }

    /// Asks for the account now, for `trigger`, as an event of the app asks the store, and returns once the asking
    /// it made, if its pace let one begin, has ended.
    func poll(_ id: QotaFolioModel.AccountID, _ trigger: PollTrigger) async {
        store.attend(id, trigger)
        await settled()
    }

    /// Returns once no asking is in the air.
    func settled() async {
        for loop in store.loops.values {
            await loop.asking?.task.value
        }
    }

    /// How the account's last asking left it, as the panel reads it.
    func phase(_ id: QotaFolioModel.AccountID) -> AccountPollPhase? {
        store.pollStatus[id]?.phase
    }

    /// The store once the run is stopped and every write so far is in, opened to read only.
    func kept() async throws -> Recorder {
        store.stop()
        await store.closeHistory()
        return try Recorder(readingOnly: file)
    }

    /// Every asking the store kept, with its answer, once every write so far is in. The store's folder goes after.
    func answered() async throws -> [(asking: Asking, answer: Data)] {
        let recorder = try await kept()
        defer {
            try? recorder.close()
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
        }
        return try await recorder.answered()
    }
}

/// The vault's catalog, which hears what the vault tells it and keeps none of it.
@MainActor
final class Uncatalogued: AccountAuthorizationStateSink {
    func recordConnected(_ id: QotaFolioModel.AccountID, revision: CredentialRevision) async {}
    func recordNeedsReauthentication(_ id: QotaFolioModel.AccountID, failedRevision: CredentialRevision?) async {}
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
