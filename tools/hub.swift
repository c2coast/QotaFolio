import Darwin
import Dispatch
import Foundation
import Hub
import Kit

/// `tools/hub`: the app's real hub on a socket path it is given, until Ctrl-C or SIGTERM stops it and
/// removes the socket's file. The shell script `tools/hub` builds this.
///
/// `--work-log <file>` writes one line for each post the hub accepts: the Mac's time in epoch
/// milliseconds, a space, and the session's week as a word. The words are Kit's `SessionWeek.word`: `unknown`
/// before the session's limits are read, `none` when they hold no week, and an ISO time when they hold one.
@main
enum HubTool {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let log = arguments.count == 3 && arguments[1] == "--work-log" ? arguments[2] : nil
        guard arguments.count == 1 || log != nil, !arguments[0].hasPrefix("-") else {
            say("usage: tools/hub <socket path> [--work-log <file>]")
            exit(64)
        }
        let socket = URL(filePath: arguments[0])
        let workLog = log.map { WorkLog(path: $0) }
        let posted: (@Sendable (SessionWeek) -> Void)? = workLog.map { workLog in { @Sendable week in workLog.add(week) } }
        let hub = Hub(socket: socket, posted: posted, refused: { row in say("tools/hub: skipped a row of agent \(row.id ?? "with no id"): \(row.why)") })
        do {
            try await hub.start()
        } catch {
            say("tools/hub: \(error)")
            exit(1)
        }

        let (stops, stop) = AsyncStream.makeStream(of: Int32.self)
        let sources = [SIGINT, SIGTERM].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler { @Sendable in stop.yield(number) }
            source.resume()
            return source
        }
        say("tools/hub: answering on \(socket.path), pid \(getpid()). Ctrl-C stops it.")
        for await _ in stops { break }
        await hub.stop()
        sources.forEach { $0.cancel() }
        say("tools/hub: stopped, and the socket's file is removed.")
    }

    static func say(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }
}

/// The work log: a line for each accepted post, written as it comes so a reader sees it at once.
final class WorkLog: @unchecked Sendable {
    private let handle: FileHandle?
    private let lock = NSLock()

    init(path: String) {
        FileManager.default.createFile(atPath: path, contents: nil)
        handle = FileHandle(forWritingAtPath: path)
        if handle == nil { HubTool.say("tools/hub: cannot write \(path).") }
    }

    func add(_ week: SessionWeek) {
        let line = "\(Int64((Date().timeIntervalSince1970 * 1000).rounded())) \(week.word)\n"
        lock.withLock { _ = try? handle?.write(contentsOf: Data(line.utf8)) }
    }
}
