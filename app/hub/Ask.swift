import Darwin
import Foundation

/// What a caller heard when it asked the hub one question.
public nonisolated enum Heard: Equatable, Sendable {
    /// The hub answered, with this status and text.
    case answer(status: Int, text: String)
    /// No socket's file, or a file nobody listens on: the app is not running.
    case notRunning
    /// The deadline passed with no whole answer: the app is paused, or too busy to answer.
    case silent
    /// Anything else, with its `errno`.
    case failed(errno: Int32)
}

extension Hub {
    /// Asks the room, as `qota room [agent]` does: the caller's room, or one agent of it. `width` is the
    /// terminal's columns. One deadline holds for the whole exchange. It blocks, so never call it on the main thread.
    public nonisolated static func askRoom(
        _ socket: URL, agent: String? = nil, width: Int? = nil, within deadline: Duration = .seconds(3)
    ) -> Heard {
        var parts = URLComponents()
        parts.path = "/v1/room"
        let query = [agent.map { URLQueryItem(name: "agent", value: $0) }, width.map { URLQueryItem(name: "width", value: String($0)) }]
            .compactMap { $0 }
        parts.queryItems = query.isEmpty ? nil : query
        return ask(socket, "GET \(parts.percentEncodedPath)\(parts.percentEncodedQuery.map { "?" + $0 } ?? "")", within: deadline)
    }

    /// Asks the Health list, as `qota doctor` does. The app writes the text, so its permissions are the app's own.
    /// It blocks, so never call it on the main thread.
    public nonisolated static func askHealth(_ socket: URL, within deadline: Duration = .seconds(3)) -> Heard {
        ask(socket, "GET /v1/health", within: deadline)
    }

    /// Asks for an estimate with this body, one JSON object that Kit's `EstimateAsk` reads, as `tools/estimate --hub` does. It blocks, so never call it on the
    /// main thread of an app.
    public nonisolated static func askEstimate(_ socket: URL, _ body: Data, within deadline: Duration = .seconds(30)) -> Heard {
        ask(socket, "POST /v1/estimate", body, within: deadline)
    }

    /// Sends one request line, with a body when there is one, and reads its answer. `line` is the method and the target, such as `GET /v1/room`.
    nonisolated static func ask(_ socket: URL, _ line: String, _ body: Data = Data(), within deadline: Duration) -> Heard {
        let end = ContinuousClock.now + deadline
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return .failed(errno: errno) }
        defer { close(fd) }
        var one: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size)) == 0 else { return .failed(errno: errno) }
        var address = sockaddr_un()
        let path = Array(socket.path.utf8)
        guard path.count < MemoryLayout.size(ofValue: address.sun_path) else { return .failed(errno: ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path + [0]) }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return errno == ENOENT || errno == ECONNREFUSED ? .notRunning : .failed(errno: errno) }

        let length = body.isEmpty ? "" : "content-length: \(body.count)\r\n"
        let request = Array("\(line) HTTP/1.1\r\nhost: qotafolio\r\n\(length)connection: close\r\n\r\n".utf8) + body
        guard request.withUnsafeBytes({ write(fd, $0.baseAddress, $0.count) }) == request.count else { return .failed(errno: errno) }
        var received: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 64 << 10)
        while true {
            if let (heard, _) = answer(in: received) { return heard }
            let left = ContinuousClock.now.duration(to: end)
            guard left > .zero else { return .silent }
            var ready = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let polled = poll(&ready, 1, Int32(left / .milliseconds(1)) + 1)
            if polled < 0, errno == EINTR { continue }
            guard polled >= 0 else { return .failed(errno: errno) }
            guard polled > 0 else { return .silent }
            let n = read(fd, &chunk, chunk.count)
            guard n > 0 else { return n == 0 ? .failed(errno: ECONNRESET) : .failed(errno: errno) }
            received += chunk[..<n]
        }
    }

    /// The first answer in `bytes`, once all of it has come, and how many bytes it took: its status line, its
    /// head, and as many bytes as its length says.
    nonisolated static func answer(in bytes: some RandomAccessCollection<UInt8>) -> (Heard, Int)? {
        let bytes = Array(bytes)
        guard let blank = bytes.firstRange(of: [13, 10, 13, 10]) else { return nil }
        let head = String(decoding: bytes[..<blank.lowerBound], as: UTF8.self).lowercased().split(separator: "\r\n")
        guard let status = head.first?.split(separator: " ").dropFirst().first.flatMap({ Int($0) }) else { return (.failed(errno: EPROTO), bytes.count) }
        let length = head.dropFirst().lazy.compactMap { line -> Int? in
            guard line.hasPrefix("content-length:") else { return nil }
            return Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces))
        }.first ?? 0
        guard bytes.count - blank.upperBound >= length else { return nil }
        let text = String(decoding: bytes[blank.upperBound ..< blank.upperBound + length], as: UTF8.self)
        return (.answer(status: status, text: text), blank.upperBound + length)
    }
}
