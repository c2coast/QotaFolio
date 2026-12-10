import Foundation
import Kit

/// A recording of `recordings/room/`, read through Kit as the Deck's page reads it: the posts of a stand-in session
/// taken in order, and the cards after the nth. `tools/standin-casts/README.md` lists each recording's agents and
/// the rule each case is for; the tests that use this read the cast, and never the code's own answer.
enum DeckRecording {
    /// The main loop's seat: a Claude Code process, pid 1000, started the shell that asks.
    static let asker: [Int32] = [4242, 1000]

    /// The cards of recording `name` after its `n`th post (counted from 1), at the time of that post.
    static func cards(_ name: String, after n: Int) throws -> [Card] {
        let posts = try RoomContractTests.recorded(name)
        var room = Room()
        for post in posts[..<n] { _ = room.take(post.body, from: post.pid, at: post.at) }
        return room.cards(for: asker, at: posts[n - 1].at).cards
    }

    /// The same cards as the page reads them.
    static func json(_ name: String, after n: Int) throws -> String {
        let posts = try RoomContractTests.recorded(name)
        var room = Room()
        for post in posts[..<n] { _ = room.take(post.body, from: post.pid, at: post.at) }
        return room.cards(for: asker, at: posts[n - 1].at).json()
    }

    // MARK: Units, as a cast says them

    static func prose(_ sentences: String..., newest: Bool = false) -> TranscriptUnit { .prose(sentences: sentences, newest: newest) }

    /// The brief of an agent of the main session: a message from `lead`.
    static func brief(_ text: String) -> TranscriptUnit { .notice(text: "from lead: " + text, count: 1) }

    static func action(_ verb: String, _ object: Object?, count: Int = 1, running: Bool = false) -> TranscriptUnit {
        .action(Action(verb, object, count: count, running: running))
    }

    /// A shell call with a description, which a card says as it is written.
    static func shell(_ description: String, count: Int = 1, running: Bool = false) -> TranscriptUnit {
        action("$", .text(description), count: count, running: running)
    }

    /// The units without the result of an action that did not fail: a count of lines comes from the files and the
    /// stand-in, and no rule of the cards is about it. A failure keeps its result, because the rule is about that.
    static func bare(_ units: [TranscriptUnit]) -> [TranscriptUnit] {
        units.map { unit in
            guard case .action(var a) = unit, !a.failed else { return unit }
            a.result = nil
            return .action(a)
        }
    }
}
