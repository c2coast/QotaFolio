import Darwin
import Foundation

/// Plays a workflow's script before it runs: the wall between a script that a stranger wrote and a person's files.
///
/// `qota` starts itself once more for each script. That process is given the script and nothing of the person's: no variable of
/// the environment, the folder `/`, and three pipes. It reads the board and the script, and then shuts itself in: from there
/// on macOS lets it compute and do nothing else, no file, no program, no server. Only then is the script played, in an engine
/// that holds the language and no function of ours. A script that never ends, or that fills the memory, ends that process and
/// not the command: `BoardWatch` sees to it.
nonisolated struct BoardPlayer {
    let folder: URL

    /// The word after `board` by which `qota` starts itself as the player. Nobody else has a use for it.
    static let word = "player"
    private static let seconds = 20, megabytes = 600, longestAnswer = 4 << 20

    private struct Hand: Codable {
        let script: String, options: String
    }

    /// The answer of `play(script, options)` of the board's player, as JSON.
    func play(_ script: String, _ options: String) throws -> String {
        guard let program = Bundle.main.executableURL?.resolvingSymlinksInPath() else { throw Board.Failure(description: "qota does not find itself, so it played no script.") }
        let player = Process(), hand = Pipe(), out = Pipe(), wrong = Pipe()
        player.executableURL = program
        player.arguments = ["board", Self.word]
        player.environment = [:]
        player.currentDirectoryURL = URL(filePath: "/")
        player.standardInput = hand
        player.standardOutput = out
        player.standardError = wrong
        // Its own watch ends it first. This one is for a player that could not keep it.
        guard let said = player.output(from: out, within: Double(Self.seconds) + 10, handing: (hand, try JSONEncoder().encode(Hand(script: script, options: options)))) else {
            throw Board.Failure(description: "The player could not be started.")
        }
        guard player.terminationReason == .exit, player.terminationStatus == 0 else {
            let why = String(decoding: wrong.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Board.Failure(description: why.isEmpty ? "The player ended without an answer." : why)
        }
        return String(decoding: said, as: UTF8.self)
    }

    /// The player's own process, from its first line to its last.
    func run() -> Never {
        do {
            let hand = try JSONDecoder().decode(Hand.self, from: FileHandle.standardInput.readDataToEndOfFile())
            let player = try Board(folder: folder).module("play.mjs", host: nil)
            // The engine reads macOS's tables of languages and time zones when a script first asks for them, and behind the wall
            // it cannot. So each is asked for here.
            player.context.evaluateScript("'a'.localeCompare('b'); (1.5).toLocaleString(); new Date(0).toLocaleString(); String(new Date(0))")
            try shutIn()
            let started = ContinuousClock.now
            let watch = BoardWatch(seconds: Double(Self.seconds), megabytes: Self.megabytes, spent: { (ContinuousClock.now - started) / .seconds(1) }) { limit in
                switch limit {
                case .time: Self.end(saying: "The script was still running after \(Self.seconds) seconds of playing, so the player stopped it.")
                case .memory: Self.end(saying: "The script took more than \(Self.megabytes) MB of memory, so the player stopped it.")
                }
            }
            let said = try player.text(of: "playJSON", [hand.script, hand.options])
            watch.end()
            guard said.utf8.count <= Self.longestAnswer else { throw Board.Failure(description: "The script made an answer of more than 4 MB, so the player kept it.") }
            FileHandle.standardOutput.write(Data(said.utf8))
            _exit(0)
        } catch {
            Self.end(saying: "\(error)")
        }
    }

    /// Ends this process with a sentence. It is cut, because a script can word its own error and a pipe that nobody reads yet
    /// holds 64 KB.
    private static func end(saying why: String) -> Never {
        FileHandle.standardError.write(Data((why.prefix(600) + "\n").utf8))
        _exit(1)
    }

    /// From here on macOS lets this process compute and nothing else, and no call takes that back. What is open already stays
    /// open, which is the three pipes. The call is in macOS's public library and has been marked old since 2012 in favour of an
    /// entitlement, which holds for a whole program from its start and so would keep `qota` from its store. It is looked up by
    /// its name, because the compiler refuses it as old. The profile is our own, as a browser's is: macOS 27 ends a process
    /// that asks for one of the profiles it has names for.
    ///
    /// Apple's page does not promise such a profile, so the wall is proven each time: a file that this process has just read may
    /// not open any more.
    private func shutIn() throws {
        typealias Check = @convention(c) (pid_t, UnsafePointer<CChar>?, Int32) -> Int32
        typealias Init = @convention(c) (UnsafePointer<CChar>, UInt64, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)
        if let check = dlsym(everywhere, "sandbox_check"), unsafeBitCast(check, to: Check.self)(getpid(), nil, 0) != 0 {
            throw Board.Failure(description: "This command runs inside a sandbox, and macOS lets no process there shut itself in further, so no script was played. Run it outside the sandbox to have the script played.")
        }
        guard let call = dlsym(everywhere, "sandbox_init"), unsafeBitCast(call, to: Init.self)("(version 1)(deny default)", 0, nil) == 0,
              open(folder.appending(path: "board.js").path, O_RDONLY) < 0 else {
            throw Board.Failure(description: "macOS did not shut the player in, so no script was played.")
        }
    }
}
