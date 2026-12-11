// The time of one push of the Deck, on both sides: Kit making the cards of a recording and their JSON, and the page's main
// thread drawing them, from perf.js, pushed as the app pushes them, every card changed in each push.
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

    public func percentile(_ p: Double) -> Double { Proof.percentile(samples, p) }

    public var passes: Bool { shown == cards && percentile(0.95) <= Self.budget }
}

/// The time Kit takes to make one push: `Room.cards(for:at:)` and the JSON the page reads, on a room already built.
public struct KitTiming: Sendable {
    /// The time of each run, in milliseconds, in the order they ran.
    public let samples: [Double]
    public let cards: Int
    /// The bytes of the JSON of one push.
    public let bytes: Int

    public func percentile(_ p: Double) -> Double { Proof.percentile(samples, p) }

    public var passes: Bool { percentile(0.95) <= Timing.budget }
}

/// The time of one `DeckHost.show` across the bridge, from the app's call to its return: the value encoded, handed to
/// the page, parsed, shown, and the answer back. The cards are the same in each, so the page redraws nothing and the
/// time is the bridge's and the page's bookkeeping.
public struct BridgeTiming: Sendable {
    /// The time of each show, in milliseconds, in the order they ran.
    public let samples: [Double]
    public let cards: Int

    public func percentile(_ p: Double) -> Double { Proof.percentile(samples, p) }
}

extension Proof {
    /// Calls `DeckHost.show` with the recording's cards after the post `shows` times, after ten untimed, in a page of the
    /// size, light, with motion reduced, each call awaited before the next.
    @MainActor
    public static func timeBridge(_ recording: Recording, after post: Int, size: CGSize, shows: Int = 300) async throws -> BridgeTiming {
        let host = DeckHost(folder: page, size: size, look: Look(lessMotion: true))
        host.patience = .seconds(120)
        try await host.load()
        let cards = recording.cards(after: post)
        let clock = ContinuousClock()
        var samples: [Double] = []
        for run in 0..<(10 + shows) {
            let start = clock.now
            try await host.show(cards)
            let took = start.duration(to: clock.now)
            if run >= 10 { samples.append(milliseconds(took)) }
        }
        return BridgeTiming(samples: samples, cards: cards.cards.count)
    }

    static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.attoseconds) / 1e15 + Double(duration.components.seconds) * 1000
    }

    /// The value under which a share `p` of the samples lie, from the nearest rank.
    static func percentile(_ samples: [Double], _ p: Double) -> Double {
        let sorted = samples.sorted()
        return sorted[min(sorted.count - 1, Int((p * Double(sorted.count)).rounded(.up)) - 1)]
    }

    /// Makes the cards of the recording after the post, and their JSON, `runs` times after ten untimed, on the Room as it
    /// stands after that post. Taking the posts into the Room is not timed: the app has done it before a push.
    public static func timeKit(_ recording: Recording, after post: Int, runs: Int = 300) -> KitTiming {
        let (room, asker, at) = recording.room(after: post)
        let clock = ContinuousClock()
        var bytes = 0
        var samples: [Double] = []
        for run in 0..<(10 + runs) {
            let start = clock.now
            let json = room.cards(for: asker, at: at).json()
            let took = start.duration(to: clock.now)
            bytes = json.utf8.count
            if run >= 10 { samples.append(milliseconds(took)) }
        }
        return KitTiming(samples: samples, cards: recording.cards(after: post).cards.count, bytes: bytes)
    }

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
