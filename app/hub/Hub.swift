import Darwin
import Dispatch
import Foundation
import Kit

/// The app's one socket. A Claude Code session posts what its agents are doing to `POST /v2/session`, the whole
/// Room, and `qota room` and the `room` tool ask `GET /v1/room`, and `qota doctor` asks `GET /v1/health`. A person who types
/// `/deck` in a session makes it ask `POST /v1/deck`. What a laid-out body of work is likely to take is asked at
/// `POST /v1/estimate`. A post of protocol 1, `POST /v1/session`, is answered 410, as is a path in a version the app does not read.
/// The hub frames the HTTP, learns the caller's process from the kernel, fills a post with what only the kernel says of
/// that process, its command line (`ClaudeFlags`) and its start, watches that process end, and hands Kit's `Room` plain
/// values: the post, the process, its ancestors and the time on the Mac's clock. The Room's rules, its text and its decks are Kit's. The hub writes nothing but the socket's file: what a request for an estimate reads and keeps is its host's.
///
/// It tells its host what each post it takes spent and the runs it says, as Kit's `Room` reads them from the post.
/// It tells its host of every change of the Room, with the newest deck of every session: a post it takes, a
/// process that ends, its own stop, and an ended agent that leaves ten minutes after it ended, for which it keeps
/// one timer, because Kit reads no clock.
///
/// The actor's executor is the serial queue every one of its dispatch sources runs on, so no socket call
/// runs on the main thread, and each handler enters the actor with `assumeIsolated`.
public actor Hub {
    public let socket: URL
    nonisolated let queue = DispatchSerialQueue(label: "net.c2coast.QotaFolio.hub")
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// The Mac's clock in milliseconds since 1970, the clock the mod's times are on.
    private let clock: @Sendable () -> Int64
    private let zone: TimeZone
    /// Told of each accepted post, after the Room took it, with the week of the session that posted.
    private let posted: (@Sendable (SessionWeek) -> Void)?
    /// Told of what each accepted post spent and the runs it says, when there is either.
    private let spent: @Sendable (Spent) -> Void
    /// Told of each row of a post, and of each entry of its `work`, that did not decode. The post was taken without it.
    private let refused: (@Sendable (SessionPost.Refused) -> Void)?
    /// Told of each change of the Room, with the newest deck of every session.
    private let changed: (@Sendable ([Deck]) -> Void)?
    /// Writes the Health list's text, given the week of each session in the Room. The app writes it, because
    /// macOS judges its permissions for each process, and the hub only carries the text. It is asked in a task of its
    /// own, so the hub's queue never waits for it, and the answer goes out when the task returns.
    private let health: (@Sendable ([SessionWeek]) async -> String)?
    /// Turns the Deck of the session in a process as a person's word says, and answers the sentence he reads. The app
    /// owns whether a Deck may show, and the hub carries the word and the sentence. Awaited as `health` is.
    private let deck: (@Sendable (DeckWord, ProcessStamp) async -> String)?
    /// Answers a request for an estimate, given who asks. Awaited as `health` is.
    private let estimate: (@Sendable (EstimateAsk, AskingLoop?) async -> EstimateAnswer)?
    private var room = Room()
    /// The decks the host was last told of.
    private var decks = Decks()
    /// The timer for the next ended agent's leaving, and the time it is set for.
    private var leaving: (timer: any DispatchSourceTimer, at: Int64)?
    private var listener: (any DispatchSourceRead)?
    private var connections: [Int32: Connection] = [:]
    /// How many connections the hub has taken: each one's serial number.
    private var taken: UInt64 = 0
    /// The watch on each process that holds a seat.
    private var watches: [Int32: any DispatchSourceProcess] = [:]
    /// What the kernel said of each process that holds a seat, read at its first post: its command line and its start.
    private var seated: [Int32: (flags: ClaudeFlags, process: ProcessStamp?)] = [:]
    /// What one read takes from a socket, made once.
    private var chunk = [UInt8](repeating: 0, count: 64 << 10)

    /// `clock` and `zone` are the Mac's, except in a test. `posted` is called on the hub's queue, once for each
    /// accepted post and for no post that got 400. `spent` is called on the hub's queue with what an accepted post
    /// spent and the runs it says, stamped with `clock`, and not for a post with neither. An older copy of the mod's post
    /// has its runs alone.
    /// `refused` is called on the hub's queue, once for each row and each entry of `work` that an accepted post
    /// skipped. `changed` is called on the hub's queue, in order, after each change of the Room that changes a deck: a deck
    /// made again, one that comes, and one that leaves. Each call holds every session's deck, so a reader that misses one loses nothing. Without it the hub makes no deck. `health` is awaited in a task
    /// for each `GET /v1/health`, with the week of each session at the time of the ask, and without it the hub answers
    /// 404 as to a question it does not know. `deck` is awaited in the same way for each `POST /v1/deck` that says a word
    /// of `/deck`'s, with the process that leads the caller's room, or the caller's own when it holds no seat. `estimate` is awaited so too for each
    /// `POST /v1/estimate` that reads, with the loop that asks, or nil when no session is known to. The
    /// connection answers its requests in order: one that comes while an answer of the host is awaited is held until
    /// that answer is written. A connection that ended meanwhile is written nothing.
    public init(
        socket: URL,
        clock: @escaping @Sendable () -> Int64 = { Int64((Date().timeIntervalSince1970 * 1000).rounded()) },
        zone: TimeZone = .current,
        posted: (@Sendable (SessionWeek) -> Void)? = nil,
        spent: @escaping @Sendable (Spent) -> Void,
        refused: (@Sendable (SessionPost.Refused) -> Void)? = nil,
        changed: (@Sendable ([Deck]) -> Void)? = nil,
        health: (@Sendable ([SessionWeek]) async -> String)? = nil,
        deck: (@Sendable (DeckWord, ProcessStamp) async -> String)? = nil,
        estimate: (@Sendable (EstimateAsk, AskingLoop?) async -> EstimateAnswer)? = nil
    ) {
        self.posted = posted
        self.spent = spent
        self.refused = refused
        self.changed = changed
        self.health = health
        self.deck = deck
        self.estimate = estimate
        self.socket = socket
        self.clock = clock
        self.zone = zone
    }

    /// Binds the socket and answers on it until `stop()`. A file at the path is removed first, so the caller
    /// holds the right to the path: the app's single-instance lease, or a tool's own folder. The socket is
    /// readable and writable by this user alone.
    public func start() throws(HubError) {
        guard listener == nil else { return }
        let path = socket.path
        var address = sockaddr_un()
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw .tooLong(path: path, bytes: bytes.count) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes + [0]) }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw .failed(call: "socket", errno: errno) }
        unlink(path)
        /// Closes what was made and says the call that failed, with its own `errno`.
        func failed(_ call: String) -> HubError {
            let error = errno
            close(fd)
            if call != "bind" { unlink(path) }
            return .failed(call: call, errno: error)
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0 else { throw failed("bind") }
        guard chmod(path, 0o600) == 0 else { throw failed("chmod") }
        guard listen(fd, 64) == 0 else { throw failed("listen") }
        guard fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) == 0 else { throw failed("fcntl") }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { @Sendable [weak self] in self?.assumeIsolated { $0.accept(from: fd) } }
        source.setCancelHandler { @Sendable in close(fd) }
        listener = source
        source.resume()
    }

    /// The week of each session in the Room now, which the Health list's views read, as `GET /v1/health` does.
    public var weeks: [SessionWeek] { room.weeks }

    /// Closes every connection, forgets the Room, tells the host that no session has a deck, and removes the
    /// socket's file.
    public func stop() {
        guard let listener else { return }
        listener.cancel()
        self.listener = nil
        connections.values.forEach(drop)
        watches.values.forEach { $0.cancel() }
        watches = [:]
        seated = [:]
        room = Room()
        roomChanged()
        unlink(socket.path)
    }

    // MARK: - Connections

    private func accept(from listening: Int32) {
        while true {
            let fd = Darwin.accept(listening, nil, nil)
            guard fd >= 0 else { return }
            // A peer that closed before this accept: macOS refuses SO_NOSIGPIPE on its socket and names no peer
            // process, and a write to it would end the whole app with SIGPIPE. So it is closed unwritten.
            var one: Int32 = 1
            guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size)) == 0,
                  fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) == 0,
                  let pid = ProcessTable.peer(of: fd)
            else {
                close(fd)
                continue
            }
            let reader = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            reader.setEventHandler { @Sendable [weak self] in self?.assumeIsolated { $0.read(fd) } }
            reader.setCancelHandler { @Sendable in close(fd) }
            taken += 1
            connections[fd] = Connection(serial: taken, fd: fd, pid: pid, reader: reader)
            reader.resume()
        }
    }

    private func read(_ fd: Int32) {
        guard let connection = connections[fd] else { return }
        while connections[fd] === connection {
            let n = chunk.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if n > 0 {
                guard !connection.closing else { continue }
                do throws(Wire.Refusal) {
                    for request in try connection.wire.read(chunk[..<n]) { handle(request, on: connection) }
                } catch {
                    connection.closing = true
                    send(.refused(error), on: connection)
                }
            } else if n < 0, errno == EINTR {
                continue
            } else {
                if n == 0 || errno != EAGAIN { drop(connection) }
                return
            }
        }
    }

    /// The hub's answer to a request: its own, or what its host answers, which is awaited.
    private enum Answer {
        case now(Response)
        case awaited(@Sendable () async -> Response)
    }

    /// Answers a request at once, except one its host answers, which is awaited off the hub's queue and written when it
    /// comes, with every request that came after it on the connection held until then, so the answers keep their order.
    private func handle(_ request: Request, on connection: Connection) {
        guard !connection.awaiting else { return connection.held.append(request) }
        switch answer(request, from: connection.pid) {
        case .now(let response):
            send(response, on: connection)
        case .awaited(let response):
            connection.awaiting = true
            let (fd, serial) = (connection.fd, connection.serial)
            Task { [weak self] in
                let response = await response()
                await self?.deliver(response, toFd: fd, serial: serial)
            }
        }
    }

    private func deliver(_ response: Response, toFd fd: Int32, serial: UInt64) {
        // The descriptor, and the object's address, may be another connection's by now: the same serial number, or
        // nothing is written.
        guard let connection = connections[fd], connection.serial == serial else { return }
        connection.awaiting = false
        send(response, on: connection)
        let held = connection.held
        connection.held = []
        for request in held { handle(request, on: connection) }
    }

    private func answer(_ request: Request, from pid: Int32) -> Answer {
        func unknown() -> Answer { .now(.text("QotaFolio has no question \(request.method) \(request.target).\n", status: 404)) }
        switch Question(request) {
        case .session(let body):
            var post: SessionPost
            do {
                post = try JSONDecoder().decode(SessionPost.self, from: body)
            } catch {
                return .now(.text("The post does not read as a session: \(SessionPost.reason(error))\n", status: 400))
            }
            let known = seated[pid] ?? (ClaudeFlags(ProcessTable.arguments(of: pid) ?? []), ProcessTable.stamp(of: pid))
            seated[pid] = known
            post.session = known.flags.fill(post.session)
            post.session.process = known.process
            let taken = room.take(post, from: pid, at: clock())
            watch(pid)
            posted?(room.week(of: pid))
            if let told = taken.spent { spent(told) }
            (post.refused + post.refusedWork).forEach { refused?($0) }
            roomChanged()
            return .now(.taken(taken, refused: post.refused))
        case .room(let agent, let width):
            return .now(.text(room.text(for: ProcessTable.ancestors(of: pid), agent: agent, width: width, at: clock(), zone: zone)))
        case .health:
            guard let health else { return unknown() }
            return .awaited { [weeks = room.weeks] in .text(await health(weeks)) }
        case .deck(let word):
            guard let deck else { return unknown() }
            guard let word else { return .now(.text(DeckWord.usage)) }
            guard let process = room.lead(of: pid) ?? ProcessTable.stamp(of: pid) else {
                return .now(.text("The process that asked has ended.\n", status: 400))
            }
            return .awaited { .text(await deck(word, process)) }
        case .estimate(let body):
            guard let estimate else { return unknown() }
            do {
                let ask = try EstimateAsk(json: body), asker = try room.asker(for: ProcessTable.ancestors(of: pid), agent: ask.agent)
                return .awaited { .estimate(await estimate(ask, asker)) }
            } catch {
                return .now(.estimate(.refused("\(error)")))
            }
        case .gone:
            return .now(.text("QotaFolio reads POST /v2/session and GET /v1/room.\n", status: 410))
        case .unknown:
            return unknown()
        }
    }

    // MARK: - Writing

    private func send(_ response: Response, on connection: Connection) {
        connection.outbox += response.bytes
        flush(connection)
    }

    /// Writes what the socket takes now, and watches for room to write the rest.
    private func flush(_ connection: Connection) {
        while !connection.outbox.isEmpty {
            let n = connection.outbox.withUnsafeBytes { write(connection.fd, $0.baseAddress, $0.count) }
            if n > 0 {
                connection.outbox.removeFirst(n)
            } else if n < 0, errno == EINTR {
                continue
            } else if n < 0, errno == EAGAIN {
                return connection.writing(true, queue: queue) { [weak self, fd = connection.fd] in self?.assumeIsolated { $0.writable(fd) } }
            } else {
                return drop(connection)
            }
        }
        connection.writing(false, queue: queue) {}
        if connection.closing { drop(connection) }
    }

    private func writable(_ fd: Int32) {
        if let connection = connections[fd] { flush(connection) }
    }

    private func drop(_ connection: Connection) {
        guard connections.removeValue(forKey: connection.fd) != nil else { return }
        connection.cancel()
    }

    // MARK: - Processes

    /// Watches a process that holds a seat, so its seat leaves when it ends.
    private func watch(_ pid: Int32) {
        guard watches[pid] == nil else { return }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        source.setEventHandler { @Sendable [weak self] in self?.assumeIsolated { $0.ended(pid) } }
        watches[pid] = source
        source.resume()
        // A process that ended before the watch began is never reported by it.
        if !ProcessTable.alive(pid) { ended(pid) }
    }

    private func ended(_ pid: Int32) {
        watches.removeValue(forKey: pid)?.cancel()
        seated[pid] = nil
        room.end(pid)
        roomChanged()
    }

    // MARK: - Decks

    /// Makes the decks of the rooms that changed, tells the host when one differs, and sets the timer for the next
    /// ended agent's leaving.
    private func roomChanged() {
        guard let changed else { return }
        let next = room.decks(after: decks, at: clock())
        if next.all != decks.all { changed(next.all) }
        decks = next
        let at = listener == nil ? nil : room.nextLeave
        guard at != leaving?.at else { return }
        leaving?.timer.cancel()
        leaving = nil
        guard let at else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        // On the wall clock, which the Room's times are on and which runs on while the Mac sleeps.
        timer.schedule(wallDeadline: .now() + .milliseconds(Int(clamping: max(0, at - clock()))), leeway: .milliseconds(50))
        timer.setEventHandler { @Sendable [weak self] in self?.assumeIsolated { $0.timeToLeave() } }
        leaving = (timer, at)
        timer.resume()
    }

    private func timeToLeave() {
        leaving?.timer.cancel()
        leaving = nil
        room.leave(at: clock())
        roomChanged()
    }
}

/// Why the hub did not start.
public nonisolated enum HubError: Error, Equatable, CustomStringConvertible {
    /// A socket's path holds at most 103 bytes.
    case tooLong(path: String, bytes: Int)
    case failed(call: String, errno: Int32)

    public var description: String {
        switch self {
        case .tooLong(let path, let bytes): "The socket's path is \(bytes) bytes, and a socket's path holds at most 103: \(path)"
        case .failed(let call, let errno): "\(call) failed: \(String(cString: strerror(errno)))"
        }
    }
}
