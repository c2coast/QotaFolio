import Darwin
import Foundation
@testable import Hub
import Kit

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

    /// A session's post, as the mod sends it: protocol 1, or protocol 2 when `whole`.
    static func post(_ json: String, whole: Bool = false) -> String {
        "POST /v\(whole ? 2 : 1)/session HTTP/1.1\r\nhost: qotafolio\r\ncontent-type: application/json\r\ncontent-length: \(json.utf8.count)\r\n\r\n" + json
    }

    func send(_ text: String) {
        let bytes = Array(text.utf8)
        _ = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    }

    /// The next `count` answers, or as many as came within three seconds. A closed connection reads as `.notRunning`.
    /// `slowly` reads a kilobyte at a time, a millisecond apart, so the hub's socket fills and it writes in parts.
    func answers(_ count: Int, slowly: Bool = false) -> [Heard] {
        var heard: [Heard] = []
        let end = ContinuousClock.now + .seconds(3)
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

/// A hub on a socket in a new temporary folder, at the moment `now` in UTC, stopped and removed after `body`.
func withHub(
    at now: Int64, posted: (@Sendable (SessionWeek) -> Void)? = nil, refused: (@Sendable (SessionPost.Refused) -> Void)? = nil,
    _ body: (Hub, URL) async throws -> Void
) async throws {
    let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "hub-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let socket = folder.appending(path: "h.sock")
    let hub = Hub(socket: socket, clock: { now }, zone: TimeZone(identifier: "UTC")!, posted: posted, refused: refused)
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

/// True once `holds` is true, asked every 10 ms for at most `limit`.
func within(_ limit: Duration, _ holds: () -> Bool) async throws -> Bool {
    let end = ContinuousClock.now + limit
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

/// What a hub's `refused` closure was called with, in order.
final class Skipped: @unchecked Sendable {
    private let lock = NSLock()
    private var rows: [SessionPost.Refused] = []
    var all: [SessionPost.Refused] { lock.withLock { rows } }
    func add(_ row: SessionPost.Refused) { lock.withLock { rows.append(row) } }
}

/// What a hub's `posted` closure was called with, in order.
final class Told: @unchecked Sendable {
    private let lock = NSLock()
    private var weeks: [SessionWeek] = []
    var all: [SessionWeek] { lock.withLock { weeks } }
    func add(_ week: SessionWeek) { lock.withLock { weeks.append(week) } }
}
