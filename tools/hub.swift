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
///
/// `--deck-log <file>` writes one line for each change the hub tells its host of: the Mac's time in epoch
/// milliseconds, then for each session's deck a space, its session id, its focus and its count of cards, joined by
/// `:`. A change that leaves no deck is the time alone.
@main
enum HubTool {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        var logs: [String: String] = [:]
        var rest = arguments.dropFirst()
        while rest.count >= 2, let flag = rest.first, ["--work-log", "--deck-log"].contains(flag), logs[flag] == nil {
            logs[flag] = rest.dropFirst().first
            rest = rest.dropFirst(2)
        }
        guard let path = arguments.first, !path.hasPrefix("-"), rest.isEmpty else {
            say("usage: tools/hub <socket path> [--work-log <file>] [--deck-log <file>]")
            exit(64)
        }
        let socket = URL(filePath: path)
        let workLog = logs["--work-log"].map { WorkLog(path: $0) }
        let deckLog = logs["--deck-log"].map { WorkLog(path: $0) }
        let posted: (@Sendable (SessionWeek) -> Void)? = workLog.map { log in { @Sendable week in log.add(" " + week.word) } }
        let changed: (@Sendable ([Deck]) -> Void)? = deckLog.map { log in
            { @Sendable decks in log.add(decks.map { " \($0.session):\($0.focus):\($0.cards.cards.count)" }.joined()) }
        }
        let refused: @Sendable (SessionPost.Refused) -> Void = { row in say("tools/hub: skipped a row of agent \(row.id ?? "with no id"): \(row.why)") }
        let hub = Hub(socket: socket, posted: posted, refused: refused, changed: changed)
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

/// A log of lines, each the time and what follows it, written as it comes so a reader sees it at once.
final class WorkLog: @unchecked Sendable {
    private let handle: FileHandle?
    private let lock = NSLock()

    init(path: String) {
        FileManager.default.createFile(atPath: path, contents: nil)
        handle = FileHandle(forWritingAtPath: path)
        if handle == nil { HubTool.say("tools/hub: cannot write \(path).") }
    }

    func add(_ said: String) {
        let line = "\(Int64((Date().timeIntervalSince1970 * 1000).rounded()))\(said)\n"
        lock.withLock { _ = try? handle?.write(contentsOf: Data(line.utf8)) }
    }
}
