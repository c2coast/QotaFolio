// The time of one push of the Deck in the page's main thread, from perf.js: Kit's cards of a recording, pushed as the
// app pushes them, every card changed in each push.
import DeckHost
import Foundation
import Kit

public struct Timing: Sendable {
    /// The time of one push in each batch, in milliseconds, in the order they ran.
    public let samples: [Double]
    public let batch: Int
    public let cards: Int
    /// How many cards show the last push's percent at the end: all of them, or the pushes did not happen.
    public let shown: Int
    public let nodes: Int

    /// The budget for one push, in milliseconds, at the 95th percentile.
    public static let budget = 8.0

    public func percentile(_ p: Double) -> Double {
        let sorted = samples.sorted()
        return sorted[min(sorted.count - 1, Int((p * Double(sorted.count)).rounded(.up)) - 1)]
    }

    public var passes: Bool { shown == cards && percentile(0.95) <= Self.budget }
}

extension Proof {
    /// Pushes the recording's cards after the post `pushes` times, each changed, after ten untimed, in batches of
    /// `batch`, in a page of the size, light, with motion reduced.
    @MainActor
    public static func time(_ recording: Recording, after post: Int, size: CGSize, pushes: Int = 600, batch: Int = 10) async throws -> Timing {
        struct Answer: Decodable { let samples: [Double]; let cards: Int; let shown: Int; let nodes: Int }
        let host = DeckHost(folder: page, size: size, look: Look(lessMotion: true))
        host.patience = .seconds(120)
        try await host.load()
        let cards = recording.cards(after: post)
        try await host.show(cards)
        let answer: Answer = try await host.ask(try script("perf.js"), ["json": cards.json(), "pushes": pushes, "batch": batch, "warm": 10])
        return Timing(samples: answer.samples, batch: batch, cards: answer.cards, shown: answer.shown, nodes: answer.nodes)
    }
}
