import Darwin
import Dispatch
import Foundation
import Health
import Hub
import Kit
import Store

/// `tools/hub`: the app's real hub on a socket path it is given, until Ctrl-C or SIGTERM stops it and
/// removes the socket's file. The shell script `tools/hub` builds this.
///
/// `--work-log <file>` writes one line for each post the hub accepts: the Mac's time in epoch
/// milliseconds, a space, and the session's week as a word. The words are Kit's `SessionWeek.word`: `unknown`
/// before the session's limits are read, `none` when they hold no week, and an ISO time when they hold one.
///
/// `--health` makes the hub answer `GET /v1/health` as the app does, for a stand-in Mac in place of the app's host: Alpha
/// signed in, Beta refused with the words `Refresh token not found or invalid`, Claude Code not connected, the Deck on, no
/// permission to read iTerm2's panes, no login item, and the sessions the Room holds, none of which can match an account
/// that has no reading. `qfv health` holds `qota doctor`'s text against it. Without `--health` the hub has no such question.
///
/// `--deck-log <file>` writes one line for each change the hub tells its host of: the Mac's time in epoch
/// milliseconds, then for each session's deck a space, its session id, its focus and its count of cards, joined by
/// `:`. A change that leaves no deck is the time alone.
///
/// `/deck` typed in a session is answered as the app answers it, by Kit's `DeckChoices`, on choices of the tool's own that
/// start with every session's Deck on. `--press-log <file>` writes one line for each: the Mac's time in epoch
/// milliseconds, the id of the process whose Deck it turns, the word, `flip`, `on` or `off`, and what the Deck then is,
/// `on` or `off`. A word that `/deck` does not take turns nothing, so it has no line.
///
/// `--store <file>` keeps what each post spent, and the runs it says, in a store at that path, made new, through the
/// Recorder's `add(_:)`, as the app keeps them: its `spend`, `agentRun` and `run` tables can then be read with `sqlite3`.
/// `run` is how a post's `work` is seen: a row for each turn. Every write is in the store when the tool has stopped.
///
/// `POST /v1/estimate` is answered from that store and kept in it, as the app does it. The store is new, so it holds no account until somebody writes
/// one into it with `sqlite3`, as `qfv estimate` does while the tool runs. It has no hidden accounts. Without `--store` the answer is that of an app whose store did not open.
@main
enum HubTool {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        var logs: [String: String] = [:]
        var rest = arguments.dropFirst()
        let health = rest.last == "--health"
        if health { rest = rest.dropLast() }
        while rest.count >= 2, let flag = rest.first, ["--work-log", "--deck-log", "--press-log", "--store"].contains(flag), logs[flag] == nil {
            logs[flag] = rest.dropFirst().first
            rest = rest.dropFirst(2)
        }
        guard let path = arguments.first, !path.hasPrefix("-"), rest.isEmpty else {
            say("usage: tools/hub <socket path> [--work-log <file>] [--deck-log <file>] [--press-log <file>] [--store <file>] [--health]")
            exit(64)
        }
        let socket = URL(filePath: path)
        let workLog = logs["--work-log"].map { WorkLog(path: $0) }
        let deckLog = logs["--deck-log"].map { WorkLog(path: $0) }
        let posted: (@Sendable (SessionWeek) -> Void)? = workLog.map { log in { @Sendable week in log.add(" " + week.word) } }
        let changed: (@Sendable ([Deck]) -> Void)? = deckLog.map { log in
            { @Sendable decks in log.add(decks.map { " \($0.session):\($0.focus):\($0.cards.cards.count)" }.joined()) }
        }
        let presses = Presses(log: logs["--press-log"].map { WorkLog(path: $0) })
        let refused: @Sendable (SessionPost.Refused) -> Void = { row in say("tools/hub: skipped a part of a post, of agent \(row.id ?? "with no id"): \(row.why)") }
        let recorder: Recorder?
        do {
            recorder = try logs["--store"].map { path in
                for file in [path, path + "-wal", path + "-shm"] { try? FileManager.default.removeItem(atPath: file) }
                return try Recorder(file: URL(filePath: path))
            }
        } catch {
            say("tools/hub: the store did not open: \(error)")
            exit(1)
        }
        // One writer, in the order the hub hands them, so that the stop can wait for the last.
        let (spends, spent) = AsyncStream.makeStream(of: Spent.self)
        let keeping = Task {
            for await one in spends {
                do { try await recorder?.add(one) } catch { say("tools/hub: the store did not keep what a post spent: \(error)") }
            }
        }
        let hub = Hub(socket: socket, posted: posted, spent: { spent.yield($0) }, refused: refused, changed: changed,
                      health: health ? standInHealth : nil, deck: { await presses.take($0, for: $1) }, estimate: { ask, asker in
            // On a 24-hour clock whatever the Mac's own, in the time zone of the environment.
            await recorder?.answer(ask, from: asker, hiding: [], TimeWords(timeZone: .current, now: Date())) { say("tools/hub: the store did not take or give what an estimate needs: \($0)") } ?? .noRecord
        })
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
        spent.finish()
        await keeping.value
        try? recorder?.close()
        sources.forEach { $0.cancel() }
        say("tools/hub: stopped, and the socket's file is removed.")
    }

    /// The health list of a stand-in Mac, given the week of each session in the Room.
    static let standInHealth: @Sendable ([SessionWeek]) -> String = { weeks in
        let accounts = [
            Account(id: AccountID("Alpha"), provider: .anthropic, name: "Alpha", order: 0, status: .connected, identity: nil),
            Account(id: AccountID("Beta"), provider: .anthropic, name: "Beta", order: 1, status: .needsSignIn(failedRevision: nil), identity: nil),
        ]
        let facts = HealthFacts(
            accounts: [
                AccountFact(id: AccountID("alpha"), name: "Alpha", provider: "Anthropic", signedIn: true),
                AccountFact(id: AccountID("beta"), name: "Beta", provider: "Anthropic", signedIn: false, reason: "Refresh token not found or invalid"),
            ],
            connection: .notConnected, deckIsOn: true, panesAreAllowed: false, paneNames: ["Accessibility"], updating: .automatic, login: nil,
            sessions: SessionsFact(weeks: weeks, accounts: accounts, newest: [])
        )
        return Health.text(facts, version: "stand-in")
    }

    static func say(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }
}

/// What `/deck` turns: Kit's rule, on choices that live as long as the tool.
actor Presses {
    private var choices = DeckChoices(byDefault: true)
    private let log: WorkLog?

    init(log: WorkLog?) { self.log = log }

    /// Takes one press, logs it, and returns the sentence the person reads.
    func take(_ word: DeckWord, for process: ProcessStamp) -> String {
        let said = choices.take(word, for: process)
        log?.add(" \(process.pid) \(word) \(choices.shows(process) ? "on" : "off")")
        return said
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
