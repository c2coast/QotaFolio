import Foundation
import Kit
import Testing

/// The recordings `cards-3` and `cards-5`, read by Kit. The casts are in `tools/standin-casts/`, and each value is
/// worked out by hand from the cast and the rule of `kit/room/Cards.swift`: a context of 490 000 tokens in a window
/// of a million is 49%, and so on. The posts are counted from 1.
@Suite("The cards of cards-3 and cards-5")
struct DeckSmallRecordingsTests {
    typealias R = DeckRecording

    // MARK: cards-3

    @Test("cards-3, post 10: three cards in start order, each with its model, its effort and its context band")
    func threeCards() throws {
        let cards = try R.cards("cards-3", after: 10)
        #expect(cards.map(\.name) == ["Time each step of the export", "Read the exporter code", "Check what the docs say about batching"])
        // The third agent was launched with no model: it runs on its parent's, opus at medium.
        #expect(cards.map(\.label) == [Label("sonnet", "medium"), Label("haiku", "low"), Label("opus", "medium")])
        // 490 000, 2 000 and 790 000 tokens of a million: 49% and 0% are plenty, 79% is low.
        #expect(cards.map(\.context) == [
            ContextLevel(percent: 49, band: .plenty), ContextLevel(percent: 0, band: .plenty), ContextLevel(percent: 79, band: .low),
        ])
        #expect(cards.allSatisfy { $0.key.hasPrefix("session-1/") })
    }

    @Test("cards-3, post 24: the same action three times in a row is one unit with its count, and the running one is shown once")
    func sameActionAgain() throws {
        let profile = try R.cards("cards-3", after: 24)[0]
        // The cast times the render step three times in a row, each with the same description. The third still runs.
        #expect(R.bare(profile.transcript) == [
            R.brief("Time the load, render and write steps of the nightly export, one after the other, and report each in seconds."),
            R.prose("I will time the load step first."),
            R.shell("Time the load step"),
            R.prose("Now the render step.", newest: true),
            R.shell("Time the render step", count: 3, running: true),
        ])
    }

    @Test("cards-3, post 10: a run of Read is one unit that lists the files, and a run of one MCP operation is named by it")
    func runs() throws {
        let cards = try R.cards("cards-3", after: 10)
        let reader = cards[1], docs = cards[2]
        // The first turn reads three files at once: one unit with their names. The cast then says the same sentence
        // in two more steps, each followed by one Read. Prose stands between them, so no run joins and no sentence
        // repeats in a row: each stays a unit, and a path of two segments is kept whole.
        #expect(R.bare(reader.transcript) == [
            R.brief("Read src/exporter.py, src/render.py and src/config.py, and say how a row gets from the database to the file."),
            R.prose("Let me read the three files."),
            R.action("Read", .files(["exporter.py", "render.py", "config.py"])),
            R.prose("Let me read the three files."),
            R.action("Read", .path("src/config.py")),
            R.prose("Let me read the three files."),
            R.action("Read", .path("src/render.py")),
            R.prose("The exporter hands each row to render.row, which joins the columns, and the batch setting in config.py is 1.", newest: true),
        ])
        // Three searches of the docs server, with other words each time: one unit named by the operation, three times.
        #expect(R.bare(docs.transcript) == [
            R.brief("Search the project docs for how the export should batch its rows."),
            R.action("Docs", .text("search"), count: 3),
            R.prose("The retry policy page says a batch of 500 rows is the tested size.", newest: true),
        ])
    }

    @Test("cards-3, post 32: a table in a said line is its cells joined by dots, and no dot leads a sentence")
    func table() throws {
        let profile = try R.cards("cards-3", after: 32)[0]
        let last = try #require(profile.transcript.last)
        guard case .prose(let sentences, let newest) = last else {
            Issue.record("the last unit is not prose: \(last)")
            return
        }
        #expect(newest)
        #expect(sentences.first == "The numbers are in.")
        let cells = "Step · Time · load · 4.2 s · render · 11.8 s · write · 2.1 s"
        #expect(sentences.dropFirst().joined(separator: " ").hasPrefix(cells))
        #expect(sentences.allSatisfy { !$0.hasPrefix("·") && !$0.contains("|") && !$0.contains("---") })
    }

    // MARK: cards-5

    @Test("cards-5, post 31: five cards, the usage limit says Failed with its reason, and the hand-stopped one says Stopped with none")
    func failedAndStopped() throws {
        let cards = try R.cards("cards-5", after: 31)
        #expect(cards.map(\.name) == ["Draft the 2.4 changelog", "Run the unit tests", "Run the style check", "Update the install guide", "Watch the staging build"])
        #expect(cards.map(\.label) == [Label("haiku", "low"), Label("sonnet", "medium"), Label("opus", "high"), Label("opus", "medium"), Label("haiku", "low")])
        let reason = "API Error: Request rejected (429) · You have hit your usage limit for this plan."
        #expect(cards.map(\.state) == [.finished, .finished, .failed(reason: reason), .finished, .stopped])
        let json = try R.json("cards-5", after: 31)
        #expect(json.contains(#""failure":{"reason":"API Error: Request rejected (429) · You have hit your usage limit for this plan.","word":"Failed"}"#))
        #expect(json.contains(#""failure":{"word":"Stopped"}"#))
        #expect(json.components(separatedBy: #""failure""#).count == 3, "only the two have a failure")
    }

    @Test("cards-5, post 31: the context percents at 50, 80 and 12, with their bands")
    func bands() throws {
        // 500 000 and 800 000 tokens of a million, and the style check's 120 000 before the request that failed.
        #expect(try R.cards("cards-5", after: 31).prefix(3).map(\.context) == [
            ContextLevel(percent: 50, band: .low), ContextLevel(percent: 80, band: .nearlyGone), ContextLevel(percent: 12, band: .plenty),
        ])
    }

    @Test("cards-5, post 31: a run of reads, a write, three runs of one command and a failed raw command")
    func actions() throws {
        let cards = try R.cards("cards-5", after: 31)
        // Two Reads at once, then a Write after other words: a Write is its own unit, and its path keeps two segments.
        #expect(R.bare(cards[0].transcript) == [
            R.brief("Draft the changelog for 2.4 from the commits since 2.3 in docs/commits-2.3-2.4.txt, in the same form as docs/CHANGELOG-2.3.md, and save it as docs/CHANGELOG-2.4.md."),
            R.prose("I will read the commit list and last release's notes first."),
            R.action("Read", .files(["commits-2.3-2.4.txt", "CHANGELOG-2.3.md"])),
            R.prose("The last notes use three headings: Added, Changed and Fixed.", "I will keep them, and sort the eight commits under them."),
            R.action("Write", .path("docs/CHANGELOG-2.4.md")),
            R.prose("Done.", "The 2.4 changelog has 4 additions, 2 changes and 2 fixes, under the same three headings as 2.3.", newest: true),
        ])
        // The cast runs the suite once, says it will run it again, then runs it twice more with no word between:
        // one run, then the same action again with a count of 2. The last command has no description, so it is
        // a raw command, and `docs/integration.log` is not there, so it exits 1 and is marked as failed.
        let tests = cards[1].transcript
        #expect(R.bare(tests).dropFirst(2).dropLast() == [
            R.shell("Run the unit tests"),
            R.prose("One run is not enough to call a test flaky.", "I will run the suite again."),
            R.shell("Run the unit tests", count: 2),
            .action(Action("$", .command("cat docs/integration.log"), result: "exit 1", failed: true)),
        ][...])
        #expect(tests.last == R.prose("All 412 unit tests passed in three runs, so none is flaky.", "The integration tests were not run, because they need the staging database.", newest: true))
    }

    @Test("cards-5, post 4: the agent of its own, named by its type, is inside its parent's card, with the parent's label said once")
    func ownAgent() throws {
        let guide = try R.cards("cards-5", after: 4)[3]
        #expect(guide.name == "Update the install guide" && guide.state == .working)
        let family = try #require(guide.family)
        // The parent launched it with haiku at medium effort. Its launch has no description, so its type names it.
        #expect(family.label == Label("haiku", "medium") && family.finished == 0)
        #expect(family.agents.map(\.name) == ["general-purpose"])
        let own = try #require(family.agents.first)
        #expect(own.label == nil && own.state == .working && own.family == nil)
        // It runs its one shell call, which is its newest unit while it runs.
        #expect(own.newest == R.shell("Check the text direction", running: true))
    }

    /// The agent of its own answers in Arabic and finishes in the 9th post, which carries its last lines. Claude Code
    /// never says it idle between its answer and its end, so no post shows that answer as its newest unit.
    @Test("cards-5, post 9 and 10: the agent of its own folds into a count once it finished, and its line written right to left reaches its parent whole")
    func rightToLeft() throws {
        let arabic = "لا توجد بيانات لهذا الأسبوع بعد."
        // From post 9 it has finished: no place of its own, and a count of 1.
        let finished = try R.cards("cards-5", after: 9)[3]
        #expect(finished.family?.agents == [] && finished.family?.finished == 1)
        // Post 10 carries its parent's lines, which say what it answered.
        let guide = try R.cards("cards-5", after: 10)[3]
        #expect(guide.transcript.contains(.notice(text: "general-purpose finished: " + arabic, count: 1)))
        // No name of this recording is written right to left, and the page marks a name only.
        let json = try R.json("cards-5", after: 10)
        #expect(!json.contains(#""rightToLeft":true"#))
    }
}
