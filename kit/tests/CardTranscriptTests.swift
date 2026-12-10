import Foundation
import Kit
import Testing

/// What a card's transcript says, rule by rule, on lines written by hand. Each expected unit is worked out by hand
/// from the rule in `Cards.swift`.
@Suite("A card's transcript")
struct CardTranscriptTests {
    typealias H = Hand

    @Test("A table's cells are joined by dots, and markdown in a block being written is plain text")
    func plainText() {
        #expect(H.units([H.said("| Step | Result | |---|---| | build | pass |")]) == [.prose(sentences: ["Step · Result · build · pass"], newest: true)])
        let writing = #""writing": {"head": "I changed **two** files in `kit/room`. The tests pass.", "tail": "I changed **two** files in `kit/room`.\nThe tests pass."}"#
        #expect(H.units([], phase: "writing", doing: writing) == [
            .prose(sentences: ["I changed two files in kit/room.", "The tests pass."], newest: true),
        ])
    }

    @Test("Prose splits after . ! ? and a closing quote, before a word not in lower case, and after full stops of Chinese and Japanese")
    func sentences() {
        #expect(H.units([H.said("It reads e.g. this one. Then 2 more! Is it done? yes it is. 終わりました。次へ")]) == [
            .prose(sentences: ["It reads e.g. this one.", "Then 2 more!", "Is it done? yes it is.", "終わりました。", "次へ"], newest: true),
        ])
        #expect(H.units([H.said(#"He said "stop." Then he left."#)]) == [.prose(sentences: [#"He said "stop.""#, "Then he left."], newest: true)])
    }

    @Test("The same prose twice in a row is one unit, and only the newest prose is marked newest")
    func sameProse() {
        #expect(H.units([H.said("Done."), H.said("Done."), H.ran("Bash", "Run the tests"), H.said("Done.")]) == [
            .prose(sentences: ["Done."], newest: false),
            .action(Action("$", .text("Run the tests"))),
            .prose(sentences: ["Done."], newest: true),
        ])
    }

    @Test("A notice seen before moves to its newest place with its count, and a compaction says its sizes")
    func notices() {
        let lines = [H.message(from: "user", "go on"), H.said("First."), H.compacted(150_000, 30_000), H.message(from: "user", "go on")]
        #expect(H.units(lines) == [
            .prose(sentences: ["First."], newest: true),
            .notice(text: "context compacted, 150k to 30k", count: 1),
            .notice(text: "from you: go on", count: 2),
        ])
    }

    @Test("The same action again is one unit with its count, and the newest run's result")
    func sameAction() {
        let lines = [H.ran("Bash", "make check", "exit 0 · 3 lines"), H.ran("Bash", "make check", "exit 1", ok: false)]
        #expect(H.units(lines) == [.action(Action("$", .command("make check"), result: "exit 1", failed: true, count: 2))])
    }

    @Test("A result says a count or a failure, and nothing when it only says the tool ran")
    func results() {
        let lines = [
            H.ran("Bash", "Start the server", "in the background"), H.ran("Edit", "kit/room/Cards.swift", "done"),
            H.ran("Bash", "make test", "exit 0 · 0 lines"), H.ran("Write", "notes.md", "refused", ok: false),
            H.ran("Bash", "Run the unit tests", "exit 0 · 0 lines"), H.ran("Bash", "List the logs", "exit 0 · 1 lines"), H.ran("Read", "notes.md", "0 lines"),
        ]
        #expect(H.units(lines) == [
            .action(Action("$", .text("Start the server"))),
            .action(Action("Edit", .path("room/Cards.swift"))),
            .action(Action("$", .command("make test"))),
            .action(Action("Write", .path("notes.md"), result: "refused", failed: true)),
            // A count of nothing says nothing and is left out. A count of one or more stays.
            .action(Action("$", .text("Run the unit tests"))),
            .action(Action("$", .text("List the logs"), result: "1 lines")),
            .action(Action("Read", .path("notes.md"))),
        ])
    }

    @Test("A run of one MCP operation is one unit named by the operation, under its server's name")
    func mcp() {
        let lines = [
            H.ran("mcp__github__get_file_contents", "README.md", "done"), H.ran("mcp__github__get_file_contents", "Package.swift", "done"),
            H.ran("mcp__plugin_quartermaster_attilus__find_client", ""),
        ]
        #expect(H.units(lines) == [
            .action(Action("Github", .text("get file contents"), count: 2)),
            .action(Action("Attilus", .text("find client"))),
        ])
    }

    @Test("A run of reads, edits, writes, greps or globs lists what it touched, and a failure breaks the run")
    func runs() {
        let lines = [
            H.ran("Read", "kit/room/Room.swift", "291 lines"), H.ran("Read", "kit/room/Said.swift", "261 lines"),
            H.ran("Read", "kit/room/Room.swift", "291 lines"), H.ran("Grep", "fullness", "2 files"), H.ran("Grep", "percent", "5 files"),
            H.ran("Read", "kit/x.swift", "error", ok: false), H.ran("Read", "kit/y.swift", "3 lines"),
        ]
        #expect(H.units(lines) == [
            .action(Action("Read", .files(["Room.swift", "Said.swift"]))),
            .action(Action("Grep", .files(["fullness", "percent"]))),
            .action(Action("Read", .path("kit/x.swift"), result: "error", failed: true)),
            .action(Action("Read", .path("kit/y.swift"), result: "3 lines")),
        ])
        // A file read twice in a row, then another: one unit that lists both, with no count, since a count says how many
        // times one action ran and a list is not one action.
        let chunks = [H.ran("Read", "kit/big.swift", "400 lines"), H.ran("Read", "kit/big.swift", "400 lines"), H.ran("Read", "kit/other.swift", "9 lines")]
        #expect(H.units(chunks) == [.action(Action("Read", .files(["big.swift", "other.swift"])))])
    }

    @Test("Every launch folds into one unit at the newest launch's place")
    func launches() {
        let lines = [H.launched("k1"), H.said("Two more."), H.launched("k2"), H.ran("Bash", "Check the tree"), H.launched("k3")]
        #expect(H.units(lines) == [
            .prose(sentences: ["Two more."], newest: true),
            .action(Action("$", .text("Check the tree"))),
            .action(Action("Launched", .text("3 agents"))),
        ])
    }

    @Test("A command loses its leading cd, a path keeps two segments past a worktree and the home, and a URL and select: go")
    func objects() {
        let lines = [
            H.ran("Bash", "cd /tmp/work && make test"), H.ran("Read", "~/Desktop/worktrees/QotaFolio__feat-x__ab12/README.md"),
            H.ran("ToolSearch", "select:Read,Edit"), H.ran("Read", "~/notes/a long note.md"),
            H.ran("WebFetch", "https://example.com/docs"), H.ran("Write", "Sources/QotaFolio/App/Main.swift"),
        ]
        #expect(H.units(lines) == [
            .action(Action("$", .command("make test"))),
            .action(Action("Read", .path("README.md"))),
            .action(Action("ToolSearch", .text("Read,Edit"))),
            .action(Action("Read", .path("~/notes/a long note.md"))),
            .action(Action("WebFetch", .text("example.com/docs"))),
            .action(Action("Write", .path("App/Main.swift"))),
        ])
    }

    @Test("A tool that runs is the newest action once: a repeat counts, and a launch being typed counts as a launch")
    func running() {
        let tool = #""tool": {"name": "Bash", "caption": "make check", "others": 0}"#
        #expect(H.units([H.ran("Bash", "make check", "exit 0 · 3 lines")], phase: "tool", doing: tool) == [
            .action(Action("$", .command("make check"), count: 2, running: true)),
        ])
        let agent = #""tool": {"name": "Agent", "caption": "fan", "others": 0}"#
        #expect(H.units([H.launched("k1")], phase: "composing", doing: agent) == [.action(Action("Launched", .text("2 agents"), running: true))])
        let blank = #""tool": {"name": "Bash", "caption": "", "others": 0}"#
        #expect(H.units([H.said("Next.")], phase: "composing", doing: blank) == [.prose(sentences: ["Next."], newest: true)])
        #expect(H.units([H.said("Done.")], phase: "tool", doing: tool, status: "finished") == [.prose(sentences: ["Done."], newest: true)])
    }

    @Test("A cut tail drops its partial first sentence, and what follows a fence it closes starts whole")
    func tails() {
        let cut = #""writing": {"head": "The first part of a long block is here.", "tail": "ock ends mid-word here. The second sentence. The third is still being writ"}"#
        #expect(H.units([], phase: "writing", doing: cut) == [.prose(sentences: ["The second sentence.", "The third is still being writ"], newest: true)])
        let fence = #""writing": {"head": "Here is the code:", "tail": "  let x = 1\n```\nThen I ran it. It passed."}"#
        #expect(H.units([], phase: "writing", doing: fence) == [.prose(sentences: ["Then I ran it.", "It passed."], newest: true)])
        let open = #""writing": {"head": "Look: ``` let x", "tail": "Look:\n```\nlet x"}"#
        #expect(H.units([H.said("Before.")], phase: "writing", doing: open) == [
            .prose(sentences: ["Before."], newest: false), .prose(sentences: ["Look:"], newest: true),
        ])
    }
}
