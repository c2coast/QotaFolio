import Darwin
import Foundation

/// `qota board read | draw | say` and `qota usage --workflow`, from the words to the exit. What each does is said at the head
/// of `board/board.mjs`, and the call it reads on standard input in `board/SHAPES.md`, section 1. It reads standard input to its
/// end, so whoever starts it closes that. A script named by its path can be a whole call, so there half a second is all that is
/// waited for a word on standard input.
nonisolated enum BoardCommand {
    /// Prints the answer and exits 0, or says on standard error why there is none and exits 1. `resources` is the folder of
    /// the app's resources. `store` is asked only for a call that prices something, and never in the process that plays a
    /// stranger's script.
    static func run(_ words: [String], resources: URL, store: () async -> BoardStore) async -> Never {
        let folder = resources.appending(path: "board")
        if words == [BoardPlayer.word] { BoardPlayer(folder: folder).run() }
        // What the command computes itself. A player has a watch of its own, and git is ended by the host.
        let watch = BoardWatch(seconds: 60, megabytes: 1000, spent: BoardWatch.computed) { limit in
            let what = switch limit {
            case .time: "was still at it after a minute of computing"
            case .memory: "took more than 1,000 MB of memory"
            }
            end(saying: "The board \(what), so it stopped. Hand in fewer pages at once, or a page without what is no text.")
        }
        do {
            // A terminal would wait for a person to type a call.
            let isQuiet = words.first == "workflow" && words.count > 1 && !isSaid(within: 500)
            let input = isatty(STDIN_FILENO) == 1 || isQuiet ? nil : try? FileHandle.standardInput.readToEnd()   // none when the caller closed it
            let call = String(decoding: input ?? Data(), as: UTF8.self)
            let prices = ["draw", "say", "workflow"].contains(words.first)
            let answer = try Board(folder: folder, store: prices ? await store() : .none).answer(words, call: call)
            watch.end()
            FileHandle.standardOutput.write(Data((answer + "\n").utf8))
            exit(0)
        } catch {
            end(saying: "\(error)")
        }
    }

    /// Whether standard input has something, or has ended, within so many milliseconds.
    private static func isSaid(within milliseconds: Int32) -> Bool {
        var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        return poll(&input, 1, milliseconds) > 0
    }

    private static func end(saying why: String) -> Never {
        FileHandle.standardError.write(Data((why + "\n").utf8))
        exit(1)
    }
}
