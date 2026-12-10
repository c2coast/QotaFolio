import Foundation
import Kit
import Testing

/// The recordings `cards-8`, `cards-10`, `cards-20` and `families`, read by Kit. The casts are in
/// `tools/standin-casts/`. Each value is worked out by hand from the cast and the rule of `kit/room/Cards.swift`:
/// a context of 300 000 tokens in a window of a million is 30%, and so on. The posts are counted from 1.
@Suite("The cards of cards-8, cards-10, cards-20 and families")
struct DeckBigRecordingsTests {
    typealias R = DeckRecording
    static func plenty(_ percent: Int) -> ContextLevel { ContextLevel(percent: percent, band: .plenty) }

    // MARK: cards-8

    @Test("cards-8, post 4: eight cards in start order on every model and effort, and a context from 0 to 100 with its band")
    func eightCards() throws {
        let cards = try R.cards("cards-8", after: 4)
        #expect(cards.map(\.name) == [
            "Port the queue client", "Review the queue client tests", "Review the queue client benchmarks", "Summarise the open queue tickets",
            "Check the message schema", "Plan the rollout order", "Check the canary health", "Find the owner of each topic",
        ])
        // The tickets agent was launched with no model: it runs on its parent's, opus at medium.
        #expect(cards.map(\.label) == [
            Label("sonnet", "high"), Label("haiku", "low"), Label("haiku", "low"), Label("opus", "medium"),
            Label("sonnet", "medium"), Label("opus", "max"), Label("haiku", "medium"), Label("sonnet", "low"),
        ])
        // The cast says 300 000, 2 000, 490 000 and 999 980 tokens, then none for the schema and the rollout, which
        // have made no request yet, then 80 000 and 50 000. 999 980 is 99.998%, which rounds to 100 and is nearly gone.
        #expect(cards.map(\.context) == [
            Self.plenty(30), Self.plenty(0), Self.plenty(49), ContextLevel(percent: 100, band: .nearlyGone), nil, nil, Self.plenty(8), Self.plenty(5),
        ])
    }

    @Test("cards-8, post 41: the later contexts, and the compaction of the tickets says its sizes")
    func compaction() throws {
        let cards = try R.cards("cards-8", after: 41)
        #expect(cards[4].context == ContextLevel(percent: 60, band: .low) && cards[5].context == Self.plenty(15))
        let tickets = cards[3].transcript
        // The post holds 1 000 541 tokens before and 2 827 after, in thousands.
        #expect(R.bare(tickets) == [
            R.brief("Go through every open ticket about the queue in docs/tickets.txt and summarise them in a few lines."),
            R.prose("I will go through the open tickets one at a time."),
            .notice(text: "context compacted, 1001k to 3k", count: 1),
            R.action("Read", .path("docs/tickets.txt")),
            R.prose("The tickets are summarised.", "Three are about retries (Q-101, Q-105, Q-106), two are about ordering and ownership (Q-102, Q-103), and one is about the trace id (Q-104).",
                    "None of them blocks the switch by itself, but Q-105 is the retry counter that must move.", newest: true),
        ])
    }

    @Test("cards-8, post 41: runs of Read and of Edit, a raw command without its cd, and a run of one MCP operation")
    func actions() throws {
        let cards = try R.cards("cards-8", after: 41)
        #expect(R.bare(cards[0].transcript).dropFirst().dropLast() == [
            R.prose("I will read the client, the retry helper and the config before I change anything."),
            R.action("Read", .files(["client.py", "retry.py", "config.py"])),
            R.prose("The client builds its body in one place, so the envelope is one edit.", "The URL moves to the new queue's address."),
            R.action("Edit", .files(["client.py", "config.py"])),
        ][...])
        // `cd src/queue && ls` is a raw command: the cd goes. The next call has a description.
        #expect(R.bare(cards[1].transcript).dropFirst().dropLast() == [
            R.prose("Let me look at the tests folder first."), R.action("$", .command("ls")), R.shell("Run the client tests"),
        ][...])
        #expect(R.bare(cards[6].transcript).dropFirst().dropLast() == [
            R.prose("Asking the canary's health address."), R.action("$", .command("echo https://example.com/health/queue")),
            R.shell("Poll the canary three times"), R.action("$", .command("ls")),
        ][...])
        // Two searches of the docs server and a fetch: the run of searches is named by its operation, and the fetch is alone.
        let owners = R.bare(cards[7].transcript)
        #expect(owners.dropFirst().prefix(2) == [R.prose("Searching the docs for each topic's owner."), R.action("Docs", .text("search"), count: 2)][...])
        guard case .action(let fetch) = owners[3] else {
            Issue.record("not an action: \(owners[3])")
            return
        }
        #expect(fetch.verb == "Docs" && fetch.count == 1)
        #expect(fetch.object == .text("fetch topic ownership table"))
    }

    @Test("cards-8, post 41: select: is dropped from a ToolSearch, and a paragraph of the final answer is its first sentences, whole")
    func schema() throws {
        let schema = try R.cards("cards-8", after: 41)[4].transcript
        #expect(schema.count == 5)
        // The block holds the first 400 characters of the answer, cut at a sentence end: the first three of ten
        // sentences are 341 characters, and the fourth would make 475.
        #expect(schema[1] == R.prose(
            "The old job payload is a flat object with the account id, the amount and a retry counter.",
            "The new queue wraps the same fields in an envelope with a topic, a version and a trace id, and moves the retry counter into the envelope's headers.",
            "That is the one change that matters, because the billing worker reads the counter from the payload today."))
        #expect(R.bare([schema[2]]) == [R.action("ToolSearch", .text("WebFetch,WebSearch"))])
    }

    @Test("cards-8, posts 16, 19 and 28: a tail that starts in the middle of a sentence loses that sentence, and the one being written stays")
    func tail() throws {
        let one = "That is the one change that matters, because the billing worker reads the counter from the payload today."
        let two = "If the worker is switched first, every job looks like a first attempt, and a job that failed twice would be tried three more times."
        let three = "The version field also needs a decision: the new queue refuses an envelope with no version, so every producer must send one before the switch."
        // Post 16: the last 400 characters of the answer start at "is a flat object", in the first sentence, and end in the fourth.
        let early = try R.cards("cards-8", after: 16)[4].transcript
        #expect(early.dropFirst() == [R.prose(
            "The new queue wraps the same fields in an envelope with a topic, a version and a trace id, and moves the retry counter into the envelope's headers.",
            one, "If the worker is switched first, every job looks like a first attempt, and a", newest: true)][...])
        // Post 19: they start at "eaders.", the end of the second, and end at "I checked t".
        let middle = try R.cards("cards-8", after: 19)[4].transcript
        #expect(middle.dropFirst() == [R.prose(one, two, three, "I checked t", newest: true)][...])
        // Post 28: the answer is whole, and its last 400 characters start in the sixth sentence, at " send one before the switch."
        let late = try R.cards("cards-8", after: 28)[4].transcript
        #expect(late.dropFirst() == [R.prose(
            "I checked the five producers.", "Three already send a version.",
            "The invoice producer sends none, and the refund producer sends the string \"1\" where the schema wants the number 1.",
            "Both are one-line changes, but both must land before the queue is turned on, or the first invoice of the day will be refused and go to the dead-letter topic.",
            "The trace id is optional and can wait.", newest: true)][...])
    }

    // MARK: cards-10

    @Test("cards-10, post 5: ten cards in start order, whole names that start alike, the two builds numbered, and every label")
    func tenCards() throws {
        let cards = try R.cards("cards-10", after: 5)
        #expect(cards.map(\.name) == [
            "Check the account screen", "Check the alert rules", "Check the build (1)", "Check the build (2)", "Check the sign-in flow",
            "Check the history graph", "Check the export", "Check the about page", "Check the keyboard shortcuts", "Check the menu bar strip",
        ])
        #expect(cards.map(\.label) == [
            Label("sonnet", "medium"), Label("haiku", "low"), Label("sonnet", "low"), Label("sonnet", "low"), Label("opus", "high"),
            Label("haiku", "medium"), Label("haiku", "low"), Label("haiku", "low"), Label("sonnet", "high"), Label("opus", "medium"),
        ])
        #expect(cards.allSatisfy { $0.state == .working })
        #expect(cards[9].context == Self.plenty(49))
    }

    @Test("cards-10, post 30: the same sentence in three steps stays three units, since an action stands between each pair")
    func threeSteps() throws {
        let menu = try R.cards("cards-10", after: 30)[9]
        let again = R.prose("Looking at the menu bar strip again.")
        // The cast says the sentence before a Read and before two shell calls. Only the same prose twice in a row is one unit.
        #expect(R.bare(menu.transcript) == [
            R.brief("Go over the menu bar strip: its text, its colours and what it shows when an account is signed out."),
            again, R.action("Read", .path("docs/strip.txt")),
            again, R.shell("Open the strip with no account"),
            again, R.shell("Open the strip with two accounts"),
            R.prose("The strip shows the right text for no account, one account and two.", "The colours follow the system look.", newest: true),
        ])
    }

    // MARK: cards-20

    @Test("cards-20, post 5: twenty cards at work at once, in start order, each with its label and its context")
    func twenty() throws {
        let cards = try R.cards("cards-20", after: 5)
        let checks = [
            ("the account list", "haiku", "low"), ("the alert rules", "haiku", "low"), ("the sign-in for the first provider", "sonnet", "medium"),
            ("the sign-in for the second provider", "sonnet", "medium"), ("the sign-in for the third provider", "sonnet", "medium"),
            ("the forecast", "opus", "high"), ("the graph in dark mode", "haiku", "medium"), ("the graph in light mode", "haiku", "medium"),
            ("the menu bar strip", "haiku", "low"), ("the Room text", "sonnet", "low"), ("the hub socket", "sonnet", "high"),
            ("the store migration", "opus", "max"), ("the export to CSV", "haiku", "low"), ("the settings window", "sonnet", "medium"),
            ("the keyboard shortcuts", "haiku", "low"), ("the about page", "haiku", "low"), ("the update feed", "sonnet", "low"),
            ("the app icon sizes", "haiku", "medium"), ("the privacy text", "opus", "medium"), ("the crash reporter", "sonnet", "high"),
        ]
        #expect(cards.count == 20)
        #expect(cards.map(\.name) == checks.map { "Check " + $0.0 })
        #expect(cards.map(\.label) == checks.map { Label($0.1, $0.2) })
        #expect(cards.allSatisfy { $0.state == .working })
        // Request i has 20 000 + 7 000 i tokens of a million, rounded: 2%, 2.7%, ... Five have more: 4, 25, 50, 76 and 88%.
        let percents = [2, 3, 4, 4, 5, 25, 6, 7, 8, 8, 9, 50, 10, 11, 76, 13, 13, 14, 15, 88]
        #expect(cards.map { $0.context?.percent } == percents)
        #expect(cards.map { $0.context?.band } == percents.map { $0 >= 80 ? .nearlyGone : $0 >= 50 ? .low : .plenty })
        // Each one is on its check, which the card shows once, as the newest action.
        for (card, check) in zip(cards, checks) {
            #expect(R.bare(card.transcript).suffix(2) == [R.prose("Starting the check of \(check.0).", newest: true), R.shell("Check \(check.0)", running: true)][...])
        }
    }

    // MARK: families

    @Test("families, post 5: three parents with 1, 3 and 8 agents of their own, three levels deep, in short names, with equal names numbered")
    func families() throws {
        let cards = try R.cards("families", after: 5)
        #expect(cards.map(\.name) == ["Migrate the database layer", "Migrate the API layer", "Migrate the web client"])
        #expect(cards.map(\.label) == [Label("opus", "high"), Label("opus", "high"), Label("sonnet", "medium")])
        let (db, api, web) = (try #require(cards[0].family), try #require(cards[1].family), try #require(cards[2].family))
        #expect([db, api, web].map(\.agents.count) == [1, 3, 8] && [db, api, web].allSatisfy { $0.finished == 0 })
        // One agent: haiku at low effort. The verb Write goes, and the.
        #expect(db.label == Label("haiku", "low") && db.agents.map(\.name) == ["rollback script"] && db.agents[0].label == nil)
        // Three, each on its own label once: the tie goes to the first started, sonnet at medium. The other two say their own.
        #expect(api.label == Label("sonnet", "medium"))
        #expect(api.agents.map(\.label) == [nil, Label("sonnet", "high"), Label("haiku", "low")])
        #expect(api.agents[0].name == "account")
        // The two with one name are numbered in start order. The first of them has an agent of its own, a third level.
        // "Port" goes. Of "the report endpoints" every word is shared by more than half of the three siblings or is small,
        // so the words after the verb stay, three at most.
        #expect(api.agents.map(\.name) == ["account", "the report endpoints 1", "the report endpoints 2"])
        let third = try #require(api.agents[1].family)
        #expect(third.label == Label("haiku", "low") && third.agents.map(\.name) == ["report paging"] && third.finished == 0)
        #expect(api.agents[0].family == nil && api.agents[2].family == nil && third.agents[0].family == nil)
        // Eight, half on sonnet at low and half on haiku at low: the tie goes to the first started, sonnet. The pages said
        // the same way, 'Update', 'the' and 'page' shared by every one of them, are gone.
        #expect(web.label == Label("sonnet", "low"))
        #expect(web.agents.map(\.name) == ["sign-in", "settings", "history", "alerts", "account", "export", "about", "help"])
        #expect(web.agents.map(\.label) == [nil, Label("haiku", "low"), nil, Label("haiku", "low"), nil, Label("haiku", "low"), nil, Label("haiku", "low")])
        #expect(([db.agents, api.agents, web.agents].flatMap { $0 } + third.agents).allSatisfy { $0.state == .working })
    }

    @Test("families, post 14: the finished agents fold into a count and a parent whose agents all finished keeps its place")
    func finished() throws {
        let cards = try R.cards("families", after: 14)
        #expect(cards.map(\.state) == [.idle, .working, .working])
        // The rollback is written; its parent's turn has ended with none of its own at work.
        #expect(cards[0].family?.agents == [] && cards[0].family?.finished == 1)
        // The paging check is done; its parent has words to say about it.
        let api = try #require(cards[1].family)
        #expect(api.agents.map(\.name).first == "account")
        #expect(api.agents[1].family?.agents == [] && api.agents[1].family?.finished == 1)
        // The pages of 5, 5 and 6 seconds are done, the sign-in, the help and the account page, and start order is kept.
        let web = try #require(cards[2].family)
        #expect(web.finished == 3)
        #expect(web.agents.map(\.name) == ["settings", "history", "alerts", "export", "about"])
    }
}
