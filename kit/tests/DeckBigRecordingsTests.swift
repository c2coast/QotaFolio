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
        // The cast says 300 000, 2 000, 490 000, 999 980, 600 000, 150 000, 80 000 and 50 000 tokens, and the list
        // counts them a few tokens short as a request streams: 999 980 is 99.998%, which rounds to 100 and is nearly
        // gone, 599 998 rounds to 60, which is low, 149 998 to 15 and 49 980 to 5.
        #expect(cards.map(\.context) == [
            Self.plenty(30), Self.plenty(0), Self.plenty(49), ContextLevel(percent: 100, band: .nearlyGone),
            ContextLevel(percent: 60, band: .low), Self.plenty(15), Self.plenty(8), Self.plenty(5),
        ])
    }

    @Test("cards-8, post 49: the later contexts, and the compaction of the tickets says its sizes")
    func compaction() throws {
        let cards = try R.cards("cards-8", after: 49)
        #expect(cards[4].context == ContextLevel(percent: 60, band: .low) && cards[5].context == Self.plenty(15))
        let tickets = cards[3].transcript
        // The post holds 1 000 541 tokens before and 2 830 after, in thousands.
        #expect(R.bare(tickets) == [
            R.brief("Go through every open ticket about the queue in docs/tickets.txt and summarise them in a few lines."),
            R.prose("I will go through the open tickets one at a time."),
            .notice(text: "context compacted, 1001k to 3k", count: 1),
            R.action("Read", .path("docs/tickets.txt")),
            R.prose("The tickets are summarised.", "Three are about retries (Q-101, Q-105, Q-106), two are about ordering and ownership (Q-102, Q-103), and one is about the trace id (Q-104).",
                    "None of them blocks the switch by itself, but Q-105 is the retry counter that must move.", newest: true),
        ])
    }

    @Test("cards-8, post 49: runs of Read and of Edit, a raw command without its cd, and a run of one MCP operation")
    func actions() throws {
        let cards = try R.cards("cards-8", after: 49)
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

    @Test("cards-8, post 49: select: is dropped from a ToolSearch, and a paragraph of the final answer is its first sentences, whole")
    func schema() throws {
        let schema = try R.cards("cards-8", after: 49)[4].transcript
        #expect(schema.count == 5)
        // The block holds the first 400 characters of the answer, cut at a sentence end: the first three of ten
        // sentences are 341 characters, and the fourth would make 475.
        #expect(schema[1] == R.prose(
            "The old job payload is a flat object with the account id, the amount and a retry counter.",
            "The new queue wraps the same fields in an envelope with a topic, a version and a trace id, and moves the retry counter into the envelope's headers.",
            "That is the one change that matters, because the billing worker reads the counter from the payload today."))
        #expect(R.bare([schema[2]]) == [R.action("ToolSearch", .text("WebFetch,WebSearch"))])
    }

    @Test("cards-8, posts 21, 24 and 34: a tail that starts in the middle of a sentence loses that sentence, and the one being written stays")
    func tail() throws {
        let one = "That is the one change that matters, because the billing worker reads the counter from the payload today."
        let two = "If the worker is switched first, every job looks like a first attempt, and a job that failed twice would be tried three more times."
        let three = "The version field also needs a decision: the new queue refuses an envelope with no version, so every producer must send one before the switch."
        // Post 21: the last 400 characters of the answer start at "is a flat object", in the first sentence, and end in the fourth.
        let early = try R.cards("cards-8", after: 21)[4].transcript
        #expect(early.dropFirst() == [R.prose(
            "The new queue wraps the same fields in an envelope with a topic, a version and a trace id, and moves the retry counter into the envelope's headers.",
            one, "If the worker is switched first, every job looks like a first attempt, and a", newest: true)][...])
        // Post 24: they start at "eaders.", the end of the second, and end at "I checked t".
        let middle = try R.cards("cards-8", after: 24)[4].transcript
        #expect(middle.dropFirst() == [R.prose(one, two, three, "I checked t", newest: true)][...])
        // Post 34: the answer is whole, and its last 400 characters start in the sixth sentence, at " send one before the switch."
        let late = try R.cards("cards-8", after: 34)[4].transcript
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

    @Test("cards-10, post 23: the same sentence in three steps stays three units, since an action stands between each pair")
    func threeSteps() throws {
        let menu = try R.cards("cards-10", after: 23)[9]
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

    @Test("cards-20, post 8: twenty cards at work at once, in start order, each with its name, its label and its context")
    func twenty() throws {
        let cards = try R.cards("cards-20", after: 8)
        // Name, model, effort and the share of the window, from the cast's twenty jobs. A job's request has its percent times 10 000 tokens
        // of a million, so the percent is the cast's own: three are nearly gone (82, 88 and 91), four are low (55, 60, 64 and 79), and 49 is still plenty.
        let jobs: [(String, String, String, Int)] = [
            ("Audit licences", "haiku", "low", 3), ("Trace the double alert sound", "sonnet", "medium", 12),
            ("Port settings to the new store", "sonnet", "high", 25), ("Profile cold start", "opus", "high", 41),
            ("Draft release notes for 2.5", "haiku", "medium", 7), ("Find every caller of the old poll loop", "sonnet", "low", 18),
            ("Fix flaky retry test", "haiku", "low", 49), ("Check Sparkle feed signatures", "opus", "medium", 55),
            ("Read the keychain migration code", "sonnet", "medium", 64), ("Write tests for the pace function", "opus", "max", 79),
            ("Bump dependencies", "haiku", "low", 82), ("Compare the two forecast curves", "opus", "high", 91),
            ("Review PR 212", "sonnet", "low", 5), ("Rename Provider to Source in the docs", "haiku", "medium", 33),
            ("Summarise last week's crash logs", "sonnet", "high", 22), ("Reproduce the sign-in timeout on slow networks", "opus", "medium", 15),
            ("Dark mode icon audit", "haiku", "low", 88), ("Map the hub's error paths", "sonnet", "medium", 46),
            ("Rewrite the README install steps", "sonnet", "low", 9), ("Verify clean build on macOS 13", "haiku", "medium", 60),
        ]
        #expect(cards.count == 20)
        #expect(cards.map(\.name) == jobs.map(\.0))
        #expect(cards.map(\.label) == jobs.map { Label($0.1, $0.2) })
        #expect(cards.allSatisfy { $0.state == .working })
        #expect(cards.map { $0.context?.percent } == jobs.map(\.3))
        #expect(cards.map { $0.context?.band } == jobs.map { $0.3 >= 80 ? .nearlyGone : $0.3 >= 50 ? .low : .plenty })
    }

    @Test("cards-20, post 8: at one post the twenty live lines differ: six shell calls, four texts being written, and ten that have just read, edited, written or searched")
    func twentyLiveLines() throws {
        let cards = try R.cards("cards-20", after: 8)
        func newest(_ i: Int) -> [TranscriptUnit] { R.bare(cards[i].transcript) }
        // Six are in a shell call with a description, which the card shows once, as the newest action, after the sentence before it.
        let ready = R.prose("I will run it and watch what it prints.", newest: true)
        for (i, caption) in [(0, "Scan the lockfile for licences"), (3, "Time a cold launch five times"), (7, "Verify the signature of each feed entry"),
                             (10, "Update the package pins"), (15, "Throttle the network and sign in"), (19, "Run a clean build")] {
            #expect(newest(i).suffix(2) == [ready, R.shell(caption, running: true)][...], "card \(i)")
        }
        // Four are writing the answer, with its first 70 characters so far, after the read of the file they looked at first.
        let first = R.prose("Reading what I have before I write it up.")
        let glossary = R.action("Read", .path("docs/glossary.txt"))
        let writing = [
            (1, ["The alert sound is started in two places.", "The rule that fires it plays"]),
            (4, ["Version 2.5 adds the weekly summary to the export, a dark mode for the"]),
            (11, ["The two curves agree until the third day, and then the older one flatt"]),
            (18, ["The install steps are three lines and every one of them is right, but"]),
        ]
        for (i, sentences) in writing {
            #expect(newest(i).dropFirst() == [first, glossary, .prose(sentences: sentences, newest: true)][...], "card \(i)")
        }
        // Ten have done one quick call and wait for the model: the last unit is that call, whole.
        let done: [(Int, String, TranscriptUnit)] = [
            (2, "I know the change, so I will make it.", R.action("Edit", .path("docs/settings.txt"))),
            (5, "Searching the docs first.", R.action("Docs", .text("search callers of the old poll loop"))),
            (6, "I know the change, so I will make it.", R.action("Edit", .path("src/retry-test.txt"))),
            (8, "Reading the files that matter.", R.action("Read", .files(["keychain.txt", "migrate-notes.txt"]))),
            (9, "The cases are clear, so I will write them down.", R.action("Write", .path("tests/pace-cases.txt"))),
            (12, "Reading the files that matter.", R.action("Read", .path("docs/pr-212.diff"))),
            (13, "I know the change, so I will make it.", R.action("Edit", .path("docs/glossary.txt"))),
            (14, "Searching the docs first.", R.action("Docs", .text("search crash logs of last week"))),
            (16, "Reading the files that matter.", R.action("Read", .path("docs/icons.txt"))),
            (17, "Searching the docs first.", R.action("Docs", .text("search hub error replies"))),
        ]
        for (i, said, action) in done {
            #expect(newest(i).dropFirst() == [R.prose(said, newest: true), action][...], "card \(i)")
        }
        // No two of the twenty end alike.
        #expect(Set(cards.map { String(describing: $0.transcript.last) }).count == 20)
    }

    // MARK: families

    @Test("families, post 7: three parents with 1, 3 and 8 agents of their own, three levels deep, in short names, with equal names numbered")
    func families() throws {
        let cards = try R.cards("families", after: 7)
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
        // so the words after the verb stay, three at most, without the small word "the".
        #expect(api.agents.map(\.name) == ["account", "report endpoints 1", "report endpoints 2"])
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

    /// After the 27th post: the rollback is written, and its parent, the database layer, finished after it. The paging
    /// check is done, and its parent is asking the model what to say of it. The sign-in, help and account pages are done.
    @Test("families, post 27: the finished agents fold into a count and a finished parent keeps its place")
    func finished() throws {
        let cards = try R.cards("families", after: 27)
        #expect(cards.map(\.state) == [.finished, .working, .working])
        #expect(cards[0].family?.agents == [] && cards[0].family?.finished == 1)
        let api = try #require(cards[1].family)
        #expect(api.agents.map(\.name) == ["account", "report endpoints 1", "report endpoints 2"])
        #expect(api.agents[1].state == .working && api.agents[1].family?.agents == [] && api.agents[1].family?.finished == 1)
        // Of the eight pages, the sign-in, the account and the help page are done, and start order is kept.
        let web = try #require(cards[2].family)
        #expect(web.finished == 3)
        #expect(web.agents.map(\.name) == ["settings", "history", "alerts", "export", "about"])
    }
}
