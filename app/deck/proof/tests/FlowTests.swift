// The kept flow: each recording of the Room drawn in the Deck's page through Kit, where its agents are at work, and
// cards-5 where its agent has failed, in light and in dark, at the four rectangles of the Deck and at the Deck's
// smallest sizes, with motion reduced.
// Every card is asked the questions of questions.js, and each capture's count of "no" on each question is held to
// budget.json beside this file. The count may only fall while the recordings stand: more than the budget fails, and fewer says to lower it.
// budget.json says what happens when a recording is made again.
// A question that must be yes has a budget of zero, unless the budget names it. The host refuses no request, and
// no window of the test's own is on screen.
import DeckHost
import DeckProof
import Foundation
import Kit
import Testing

/// One drawing of the flow: a recording at a moment, at a size, in a look.
struct Capture: Sendable, CustomTestStringConvertible {
    let recording: String
    let moment: Moment
    /// Only the first cards of the moment, for a count that no recording has.
    var first: Int? = nil
    let width: Int
    let height: Int
    let scheme: Look.Scheme

    /// Its name in budget.json, such as `cards-5 failed 1251x280 dark` or `cards-20 busy first 12 308x224 light`.
    var name: String {
        "\(recording) \(moment)\(first.map { " first \($0)" } ?? "") \(width)x\(height) \(scheme == .dark ? "dark" : "light")"
    }
    var testDescription: String { name }

    /// The Deck's smallest sizes for each step of cards: the smallest rectangle of each exact shape of the step, from
    /// one column to one row, at the card that still says its name, 92 by 46 in design/tokens.json. Worked out by hand:
    /// c columns are 16 + 92c + 8(c - 1) wide, and r rows are 16 + 46r + 8(r - 1) tall. Each step is drawn from a
    /// recording with that many cards at work, or from the first cards of cards-20, and five from cards-5 with its
    /// agent failed too.
    static let smallest: [(recording: String, moment: Moment, first: Int?, sizes: [[Int]])] = [
        ("cards-3", .busy, nil, [[108, 170], [308, 62]]),
        ("cards-5", .busy, nil, [[108, 278], [508, 62]]),
        ("cards-5", .failed, nil, [[108, 278], [508, 62]]),
        ("cards-8", .busy, nil, [[108, 440], [208, 224], [408, 116], [808, 62]]),
        ("cards-10", .busy, nil, [[108, 548], [208, 278], [508, 116], [1008, 62]]),
        ("cards-20", .busy, 12, [[108, 656], [208, 332], [308, 224], [408, 170], [608, 116], [1208, 62]]),
        ("cards-20", .busy, 15, [[108, 818], [308, 278], [508, 170], [1508, 62]]),
        ("cards-20", .busy, 18, [[108, 980], [208, 494], [308, 332], [608, 170], [908, 116], [1808, 62]]),
        ("cards-20", .busy, nil, [[108, 1088], [208, 548], [408, 278], [508, 224], [1008, 116], [2008, 62]]),
    ]

    static let drawings: [(String, Moment)] = [
        ("cards-3", .busy), ("cards-5", .busy), ("cards-5", .failed), ("cards-8", .busy), ("cards-10", .busy),
        ("cards-20", .busy), ("families", .busy),
    ]
    static let rectangles = [(1251, 280), (1180, 112), (320, 260), (760, 540)]
    static let all = drawings.flatMap { recording, moment in
        rectangles.flatMap { width, height in
            [Look.Scheme.light, .dark].map { Capture(recording: recording, moment: moment, width: width, height: height, scheme: $0) }
        }
    } + smallest.flatMap { recording, moment, first, sizes in
        sizes.flatMap { size in
            [Look.Scheme.light, .dark].map {
                Capture(recording: recording, moment: moment, first: first, width: size[0], height: size[1], scheme: $0)
            }
        }
    }
}

/// budget.json: for each capture, how many cards may answer "no" to each question. A question it leaves out may
/// have none, and so may a capture it leaves out.
struct Budget: Decodable {
    let captures: [String: [String: Int]]

    static let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "budget.json")
    static func read() throws -> Budget { try JSONDecoder().decode(Budget.self, from: Data(contentsOf: file)) }
}

@MainActor
@Suite("The Deck's page, drawn from the recordings", .serialized)
struct FlowTests {
    @Test("Every card's answers keep within the capture's budget, and the host refuses no request", arguments: Capture.all)
    func capture(_ capture: Capture) async throws {
        let recording = try Recording(folder: Proof.recording(capture.recording))
        let post = try recording.post(capture.moment)
        let size = CGSize(width: capture.width, height: capture.height)
        let drawn = try await Proof.draw(recording, after: post, first: capture.first, size: size, look: Look(capture.scheme))
        let budget = try Budget.read().captures[capture.name] ?? [:]
        let noes = drawn.noes
        let at = "\(capture.name), after post \(post) of \(recording.count)"

        #expect(drawn.cards.count > 0, "\(at): no card")
        #expect(drawn.refused.isEmpty, "\(at): the host refused \(drawn.refused)")
        #expect(Proof.onScreen() == [], "\(at): a window of the test's is on screen")
        for id in budget.keys { #expect(drawn.questions.contains { $0.id == id }, "budget.json names \(id) for \(capture.name), which questions.js does not ask") }
        let over = drawn.questions.filter { noes[$0.id, default: 0] > budget[$0.id, default: 0] }
        let under = drawn.questions.filter { noes[$0.id, default: 0] < budget[$0.id, default: 0] }
        let counts = { (questions: [Question]) in
            questions.map { "\($0.id) \(noes[$0.id, default: 0]) for a budget of \(budget[$0.id, default: 0])" }.joined(separator: ", ")
        }
        if !over.isEmpty {
            Issue.record("\(at): more cards answer no than its budget allows: \(counts(over)).\n\(drawn.table)")
        }
        if !under.isEmpty {
            Issue.record("\(at): fewer cards answer no than its budget: \(counts(under)). Lower its budget in budget.json.", severity: .warning)
        }
    }

    @Test("show takes any count of cards without throwing, and draws at most twenty")
    func anyCount() async throws {
        let recording = try Recording(folder: Proof.recording("cards-20"))
        let host = DeckHost(folder: Proof.page, size: CGSize(width: 1251, height: 280), look: Look(lessMotion: true))
        try await host.load()
        // Each count is cards-20's cards, repeated under keys of their own: past twenty, the Deck must choose.
        let drawn: [Int] = try await host.ask("""
            const deck = await import("./deck.js");
            const base = JSON.parse(json).cards;
            return [0, 1, 20, 21, 40, 3, 64, 0].map((n) => {
              deck.show({ cards: Array.from({ length: n }, (_, i) => ({ ...base[i % base.length], key: `k${i}` })) });
              return document.querySelectorAll("[data-card]").length;
            });
            """, ["json": recording.cards(after: try recording.post(.busy)).json()])
        #expect(drawn == [0, 1, 20, 20, 20, 3, 20, 0])
    }

    @Test("The page answers each count of cards with the Deck's smallest sizes for its step", arguments: Capture.smallest.indices)
    func smallest(_ index: Int) async throws {
        struct Answer: Decodable { struct Size: Decodable { let width, height: Int }; let smallest: [Size] }
        let (name, moment, first, sizes) = Capture.smallest[index]
        let recording = try Recording(folder: Proof.recording(name))
        let cards = recording.cards(after: try recording.post(moment)).cards
        let host = DeckHost(folder: Proof.page, size: CGSize(width: 1251, height: 280), look: Look(lessMotion: true))
        try await host.load()
        // The step's sizes for each count it holds: one card more than the step below, and the step itself.
        let count = first ?? cards.count
        let below = [0, 3, 5, 8, 10, 12, 15, 18].last { $0 < count }!
        for n in [below + 1, count] {
            let answer = try await host.show(Cut(cards: Array(cards.prefix(n))), answer: Answer.self)
            #expect(answer.smallest.map { [$0.width, $0.height] } == sizes, "\(name) with \(n) cards")
        }
    }

    @Test("Each capture budget.json names is one the flow draws")
    func budgetNamesCaptures() throws {
        let names = Set(Capture.all.map(\.name))
        for name in try Budget.read().captures.keys { #expect(names.contains(name), "budget.json names \(name), which the flow does not draw") }
    }
}

/// The first cards of a recording, as the page reads them.
struct Cut: Encodable {
    let cards: [Card]
}
