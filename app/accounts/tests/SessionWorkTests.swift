import Darwin
import Foundation
import Kit
import OSLog
@testable import QotaFolioKit
import QotaFolioModel
import Store
import Synchronization
import Testing

/// The whole chain from a session's post to an asking: the app's hub on a socket in a temporary folder, joined by
/// `SessionWork` to the real store, which asks servers the test scripts on a clock the test moves, and records
/// into a store in a temporary folder.
///
/// The app has three accounts: Work and Home of Claude, and Codex. At 10:45:00 UTC on 10 December 2026 the
/// start asks each once and reads at once. Work's week resets at 10:00 UTC on 13 December, the week of the
/// stand-in session in `recordings/room/limits/`, and Home's at 16:00 UTC on 15 December. The clock then moves
/// 200 seconds, so every newest reading is past 180 seconds old, and the pace of an unmarked account, with
/// the panel shut, waits half an hour. An account the post's week falls on is therefore asked at once, at
/// 10:48:20, and kept as `scheduled`; any other is not asked.
@Suite("A session's work, from the hub's socket to an asking")
@MainActor
struct SessionWorkTests {
    nonisolated static let moment = Date(timeIntervalSince1970: 1_796_899_500)
    nonisolated static let work = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000D1")!)
    nonisolated static let home = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000D2")!)
    nonisolated static let codex = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000D3")!)

    /// The second post of the recording, which carries the session's limits, its week 13 December 10:00 UTC.
    @Test(.timeLimit(.minutes(1)))
    func `a post whose week Work has asks Work within a second, and nobody else`() async throws {
        try await Self.joined { desk, servers, post in
            let recorded = try Self.recorded(1)
            #expect(await post(recorded) == 200)
            #expect(await Self.within { Self.marked(desk.store.askings[Self.work]) })
            await desk.settled()
            #expect(servers.asked == [Self.work: 2, Self.home: 1, Self.codex: 1])
        }
    }

    /// The first post of the recording without its limits, as a post sent before Claude Code had an answer. Claude
    /// Code 2.1.341 tells the mod the limits at the session's start, so every post of the recording carries them.
    @Test(.timeLimit(.minutes(1)))
    func `a post with no limits asks every signed-in account of Claude, and not Codex`() async throws {
        try await Self.joined { desk, servers, post in
            let limits = #", "limits": [{"kind": "seven_day", "resetsAt": "2026-12-13T10:00:00.000Z"}]"#
            let recorded = try Self.recorded(0)
            #expect(recorded.contains(limits))
            #expect(await post(recorded.replacingOccurrences(of: limits, with: "")) == 200)
            #expect(await Self.within {
                Self.marked(desk.store.askings[Self.work]) && Self.marked(desk.store.askings[Self.home])
            })
            await desk.settled()
            #expect(servers.asked == [Self.work: 2, Self.home: 2, Self.codex: 1])
        }
    }

    /// The second post, its week moved to 20 December, which no account has.
    @Test(.timeLimit(.minutes(1)))
    func `a post whose week no account has asks nobody`() async throws {
        try await Self.joined { desk, servers, post in
            let elsewhere = try Self.recorded(1).replacingOccurrences(of: "2026-12-13T10:00:00.000Z", with: "2026-12-20T10:00:00.000Z")
            #expect(await post(elsewhere) == 200)
            await desk.settled()
            #expect(servers.asked == [Self.work: 1, Self.home: 1, Self.codex: 1])
        }
    }

    /// Whether the account's newest asking is the one a mark makes: 200 seconds after the start, kept as
    /// `scheduled`, with a reading.
    static func marked(_ asking: Asking?) -> Bool {
        guard let asking, case .reading = asking.outcome else { return false }
        return asking.at == moment + 200 && asking.trigger == .scheduled
    }

    /// Post `n` of `recordings/room/limits/posts.jsonl`, as the mod sent it. Each line is
    /// `{"at": …, "pid": …, "want": […], "body": <the post>, "answer": {…}}`, so the post is the bytes between
    /// `"body":` and `, "answer":`.
    static func recorded(_ n: Int) throws -> String {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let line = try String(contentsOf: root.appending(path: "recordings/room/limits/posts.jsonl"), encoding: .utf8)
            .split(separator: "\n")[n]
        let start = try #require(line.range(of: #""body":"#)).upperBound
        let end = try #require(line.range(of: #", "answer":"#, options: .backwards)).lowerBound
        return String(line[start..<end])
    }

    /// The three accounts started and settled, the clock moved 200 seconds, and the app's hub started on a socket
    /// joined to the store as `AppContainer` joins it. `body` posts through `post`, which returns the answer's
    /// status once the hub has handed the post's week to the main actor and the join has run.
    static func joined(_ body: (Desk, Answering, (String) async -> Int?) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "work-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let servers = Answering()
        let accounts = [config(work, "Work", .anthropic, 0), config(home, "Home", .anthropic, 1), config(codex, "Codex", .openai, 2)]
        let desk = try await opened(servers, accounts: accounts, file: folder.appending(path: "history.sqlite"))
        desk.store.start()
        await desk.settled()
        #expect(await within { desk.store.readings.values.filter { !$0.isEmpty }.count == 3 })
        servers.clock.advance(by: .seconds(200))

        let told = Told()
        let socket = folder.appending(path: "h.sock")
        let hub = AppHub(socket: socket, subsystem: "net.c2coast.QotaFolio.tests", posted: { week in
            SessionWork.report(week, among: accounts, to: desk.store)
            told.count += 1
        }, spent: { _ in })
        hub.start()
        do {
            try await body(desk, servers) { text in
                let before = told.count
                let status = await Task.detached { Self.post(text, to: socket) }.value
                #expect(await Self.within { told.count > before }, "the hub handed the main actor no week")
                return status
            }
        } catch {
            await hub.stop()
            throw error
        }
        await hub.stop()
        _ = try await desk.answered()
    }

    static func config(_ id: QotaFolioModel.AccountID, _ name: String, _ provider: AccountProvider, _ order: Int) -> AccountConfig {
        AccountConfig(id: id, name: name, provider: provider, credentialReference: CredentialReference(accountID: id),
                      displayOrder: order, authorizationState: .connected)
    }

    /// The store on the servers given, as `Polls.desk` builds one, with a sign-in for each account.
    static func opened(_ servers: Answering, accounts: [AccountConfig], file: URL) async throws -> Desk {
        let record = try await UsageRecord.open(Recorder(file: file), now: { servers.clock.wallNow() },
                                                log: Logger(subsystem: "net.c2coast.QotaFolio.tests", category: "work"))
        let network = ProviderEndpointGuard(underlying: servers, log: Unheard())
        let signIns = accounts.map { account in
            SeededSignIn(account: account.id, revision: Polls.revision, receivedAt: moment - 3_600, provider: account.provider,
                         access: Answering.token(account.id), refresh: "refresh", expiresAt: moment + 25_200,
                         providerAccount: account.provider == .openai ? "codex-workspace-1" : nil)
        }
        let vault = QotaFolioTokenVault(itemStore: try InMemoryItemStore(seeding: signIns), transport: network,
                                        now: { servers.clock.wallNow() }, sink: Uncatalogued(), log: nil, revokers: [:])
        let store = AccountsStore(
            clock: servers.clock, vault: vault, transport: network, appVersion: "1.8.0", subsystem: "net.c2coast.QotaFolio.tests",
            activityLease: Unleased(), pathMonitorFactory: { StillPath() },
            systemConditions: { PollingSystemConditions(isLowPowerModeEnabled: false, thermalPressure: .nominal) },
            displayVisibilityProbe: { DisplayVisibility(areScreensAsleep: false, isSessionLocked: false) },
            history: record)
        store.reconcile(accounts: accounts, reauthenticated: [:])
        return Desk(store: store, file: file)
    }

    /// How long a wait for the hub or the store lasts before it means hung. Each thing waited for takes milliseconds
    /// on a quiet Mac. Two checks running at once on this Mac slow it some times over, never to thirty seconds.
    nonisolated static let hung: Duration = .seconds(30)

    /// True once `holds` is true, asked every 2 ms until the wait means hung.
    static func within(_ holds: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + hung
        while ContinuousClock.now < end {
            if holds() { return true }
            try? await Task.sleep(for: .milliseconds(2))
        }
        return holds()
    }

    /// Posts `json` as the mod does, and returns the answer's status. The hub binds its socket on its own queue
    /// after its start, so a refused connection is tried again until the wait means hung.
    nonisolated static func post(_ json: String, to socket: URL) -> Int? {
        let end = ContinuousClock.now + hung
        var fd: Int32 = -1
        while fd < 0, ContinuousClock.now < end {
            fd = connected(socket)
            if fd < 0 { usleep(10_000) }
        }
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        let request = Array(("POST /v2/session HTTP/1.1\r\nhost: qotafolio\r\ncontent-type: application/json\r\n"
            + "content-length: \(json.utf8.count)\r\nconnection: close\r\n\r\n" + json).utf8)
        guard request.withUnsafeBytes({ write(fd, $0.baseAddress, $0.count) }) == request.count else { return nil }
        var received: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 4096)
        while !received.contains(10), ContinuousClock.now < end + .seconds(1) {
            var ready = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&ready, 1, 100) >= 0 else { return nil }
            guard ready.revents != 0 else { continue }
            let n = read(fd, &chunk, chunk.count)
            guard n > 0 else { break }
            received += chunk[..<n]
        }
        // The status line: `HTTP/1.1 200 OK`.
        let words = String(decoding: received, as: UTF8.self).split(separator: " ", maxSplits: 2)
        return words.count > 1 ? Int(words[1]) : nil
    }

    private nonisolated static func connected(_ socket: URL) -> Int32 {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_un()
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(socket.path.utf8) + [0]) }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard result == 0 else { close(fd); return -1 }
        return fd
    }
}

/// How many weeks the hub has handed the main actor.
@MainActor
final class Told {
    var count = 0
}

/// The providers' servers, answering each account by the token it sends, at once. Work's week resets at 10:00 UTC
/// on 13 December, Home's at 16:00 UTC on 15 December, and Codex's two windows later than both.
final class Answering: CancellableHTTPTransport {
    let clock = StandingClock(at: SessionWorkTests.moment)
    private let tokens = Mutex<[String]>([])

    static func token(_ id: QotaFolioModel.AccountID) -> String { "access-\(id.rawValue.uuidString)" }

    static let answers = [
        token(SessionWorkTests.work): #"""
            {"five_hour":null,"limits":[
              {"kind":"session","group":"session","percent":12,"resets_at":"2026-12-10T13:00:00Z","severity":"normal"},
              {"kind":"weekly_all","group":"weekly","percent":58,"resets_at":"2026-12-13T10:00:00Z","severity":"normal"}]}
            """#,
        token(SessionWorkTests.home): #"""
            {"five_hour":null,"limits":[
              {"kind":"session","group":"session","percent":30,"resets_at":"2026-12-10T14:00:00Z","severity":"normal"},
              {"kind":"weekly_all","group":"weekly","percent":20,"resets_at":"2026-12-15T16:00:00Z","severity":"normal"}]}
            """#,
        token(SessionWorkTests.codex): #"""
            {"plan_type":"plus","rate_limit":{
              "primary_window":{"used_percent":12,"limit_window_seconds":18000,"reset_at":1796910300},
              "secondary_window":{"used_percent":40,"limit_window_seconds":604800,"reset_at":1797300000}}}
            """#,
    ]

    /// How many requests each account has sent.
    var asked: [QotaFolioModel.AccountID: Int] {
        let sent = tokens.withLock { $0 }
        return Dictionary(uniqueKeysWithValues: [SessionWorkTests.work, SessionWorkTests.home, SessionWorkTests.codex].map { id in
            (id, sent.filter { $0 == Self.token(id) }.count)
        })
    }

    func start(_ request: URLRequest, maxResponseBytes: Int) -> CancellableHTTPRequest {
        let token = String(request.value(forHTTPHeaderField: "Authorization")?.dropFirst("Bearer ".count) ?? "")
        tokens.withLock { $0.append(token) }
        guard let body = Self.answers[token], let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])
        else {
            return CancellableHTTPRequest(terminal: .failure(.transport(underlying: URLError(.cannotConnectToHost))))
        }
        return CancellableHTTPRequest(terminal: .response(Data(body.utf8), response))
    }
}
