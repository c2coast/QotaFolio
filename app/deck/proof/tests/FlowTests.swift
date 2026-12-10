// The kept flow: each recording of the Room drawn in the Deck's page through Kit, where its agents are at work, and
// cards-5 where its agent has failed, in light and in dark, at the four rectangles of the Deck, with motion reduced.
// Every card is asked the questions of questions.js, and each capture's count of "no" on each question is held to
// budget.json beside this file. The count may only fall: more than the budget fails, and fewer says to lower it.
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
    let width: Int
    let height: Int
    let scheme: Look.Scheme

    /// Its name in budget.json, such as `cards-5 failed 1251x280 dark`.
    var name: String { "\(recording) \(moment) \(width)x\(height) \(scheme == .dark ? "dark" : "light")" }
    var testDescription: String { name }

    static let drawings: [(String, Moment)] = [
        ("cards-3", .busy), ("cards-5", .busy), ("cards-5", .failed), ("cards-8", .busy), ("cards-10", .busy),
        ("cards-20", .busy), ("families", .busy),
    ]
    static let rectangles = [(1251, 280), (1180, 112), (320, 260), (760, 540)]
    static let all = drawings.flatMap { recording, moment in
        rectangles.flatMap { width, height in
            [Look.Scheme.light, .dark].map { Capture(recording: recording, moment: moment, width: width, height: height, scheme: $0) }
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
        let drawn = try await Proof.draw(recording, after: post, size: size, look: Look(capture.scheme))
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

    @Test("Each capture budget.json names is one the flow draws")
    func budgetNamesCaptures() throws {
        let names = Set(Capture.all.map(\.name))
        for name in try Budget.read().captures.keys { #expect(names.contains(name), "budget.json names \(name), which the flow does not draw") }
    }
}
