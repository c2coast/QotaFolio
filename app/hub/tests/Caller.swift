import Darwin
import Foundation
@testable import Hub
import Kit

/// How long a wait for the hub lasts before it means hung. Each thing waited for takes milliseconds on a quiet Mac.
/// Two checks running at once on this Mac slow it some times over, never to thirty seconds.
let hung: Duration = .seconds(30)

/// A caller of the hub that writes the bytes it is given and reads the answers that come back.
final class Caller {
    let fd: Int32
    private var received: [UInt8] = []

    init(_ socket: URL) {
        fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_un()
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(socket.path.utf8) + [0]) }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        _ = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    deinit { close(fd) }

    /// A session's post, as the mod sends it: `POST /v2/session`, or another path when `path` says one.
    static func post(_ json: String, to path: String = "/v2/session") -> String {
        "POST \(path) HTTP/1.1\r\nhost: qotafolio\r\ncontent-type: application/json\r\ncontent-length: \(json.utf8.count)\r\n\r\n" + json
    }

    func send(_ text: String) {
        let bytes = Array(text.utf8)
        _ = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    }

    /// The next `count` answers, or as many as came before the wait means hung. A closed connection reads as `.notRunning`.
    /// `slowly` reads a kilobyte at a time, a millisecond apart, so the hub's socket fills and it writes in parts.
    func answers(_ count: Int, slowly: Bool = false) -> [Heard] {
        var heard: [Heard] = []
        let end = ContinuousClock.now + hung
        var chunk = [UInt8](repeating: 0, count: 64 << 10)
        while heard.count < count {
            if let (answer, used) = Hub.answer(in: received) {
                heard.append(answer)
                received.removeFirst(used)
                continue
            }
            var ready = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard ContinuousClock.now < end, poll(&ready, 1, 100) >= 0 else { break }
            guard ready.revents != 0 else { continue }
            let n = read(fd, &chunk, slowly ? 1024 : chunk.count)
            guard n > 0 else { return heard + [.notRunning] }
            if slowly { usleep(1000) }
            received += chunk[..<n]
        }
        return heard
    }
}

/// A hub on a socket in a new temporary folder, at the moment `now` in UTC, stopped and removed after `body`. With
/// `running`, its clock starts at `now` and runs on with the Mac's.
func withHub(
    at now: Int64, running: Bool = false, posted: (@Sendable (SessionWeek) -> Void)? = nil, spent: @escaping @Sendable (Spent) -> Void = { _ in },
    refused: (@Sendable (SessionPost.Refused) -> Void)? = nil, changed: (@Sendable ([Deck]) -> Void)? = nil,
    health: (@Sendable ([SessionWeek]) async -> String)? = nil, deck: (@Sendable (DeckWord, ProcessStamp) async -> String)? = nil,
    estimate: (@Sendable (EstimateAsk, AskingLoop?) async -> EstimateAnswer)? = nil, _ body: (Hub, URL) async throws -> Void
) async throws {
    let folder = Scratch.place("hub")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let socket = folder.appending(path: "h.sock")
    let start = ContinuousClock.now
    let clock: @Sendable () -> Int64
    if running {
        clock = { now + start.duration(to: .now).milliseconds }
    } else {
        clock = { now }
    }
    let hub = Hub(socket: socket, clock: clock, zone: TimeZone(identifier: "UTC")!, posted: posted, spent: spent, refused: refused, changed: changed,
                  health: health, deck: deck, estimate: estimate)
    do {
        try await hub.start()
        try await body(hub, socket)
    } catch {
        await hub.stop()
        try? FileManager.default.removeItem(at: folder)
        throw error
    }
    await hub.stop()
    try FileManager.default.removeItem(at: folder)
}

/// Ends a child process and waits for its end. `waitUntilExit` spins a run loop, and on a thread of the test's pool
/// that loop can wait for ever after the child has gone, as a hub test did.
func end(_ child: Process) async {
    guard child.isRunning else { return }
    await withCheckedContinuation { (ended: CheckedContinuation<Void, Never>) in
        child.terminationHandler = { _ in ended.resume() }
        child.terminate()
    }
}

/// True once `holds` is true, asked every 10 ms until the wait means hung.
func within(_ holds: () -> Bool) async throws -> Bool {
    let end = ContinuousClock.now + hung
    while ContinuousClock.now < end {
        if holds() { return true }
        try await Task.sleep(for: .milliseconds(10))
    }
    return holds()
}

extension Heard {
    var text: String {
        if case .answer(_, let text) = self { return text }
        return "\(self)"
    }
}

/// What a hub's `posted`, `spent` or `changed` closure was called with, in order.
final class Told<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Value] = []
    var all: [Value] { lock.withLock { values } }
    func add(_ value: Value) { lock.withLock { values.append(value) } }
}

extension Duration {
    var milliseconds: Int64 { components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000 }
}
