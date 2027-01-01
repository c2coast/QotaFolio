import Foundation

/// The models of a record by their ids, each read once: its family, and what a turn of it took in dollars at the list's price,
/// which is a unit of work and what nobody pays. No text says it. `PointsTaken` turns it into percent.
struct ModelPrices {
    private var models: [String: (family: FanOut.Family, price: ListPrice?)] = [:]

    /// `ids`: the models of a record, each as often as it likes.
    init(_ ids: some Sequence<String>) {
        // A model of anybody else has no family, whatever its name holds.
        for id in ids where models[id] == nil && id.hasPrefix("claude-") {
            guard let family = FanOut.Family(rawValue: ModelName(id).family) else { continue }
            models[id] = (family, ListPrice(of: "claude-" + ModelName(id).short))
        }
    }

    func family(of id: String) -> FanOut.Family? { models[id]?.family }

    /// The units a turn took. Nil for a model with no price yet.
    func units(of run: Run) -> Double? {
        guard let model = models[run.model], let price = model.price else { return nil }
        return price.dollars(for: run.tokens) * (model.family == .haiku ? ListPrice.tallHaikuRise(run) : 1)
    }
}

extension ListPrice {
    /// Above this many tokens of context a request to Haiku costs so many times as much.
    static let tallHaiku = 100_000, tallHaikuTimes = 5.0

    /// How many times its plain price a turn of Haiku took. A turn says the context of its first request and of its last,
    /// so the others are taken on a straight line between them, and the tokens above the line are those of the requests
    /// that stand above it.
    static func tallHaikuRise(_ run: Run) -> Double {
        guard run.requests > 0, max(run.first, run.last) > tallHaiku else { return 1 }
        let step = run.requests > 1 ? Double(run.last - run.first) / Double(run.requests - 1) : 0
        let contexts = (0..<run.requests).map { Double(run.first) + step * Double($0) }
        let tall = contexts.reduce(0) { $1 > Double(tallHaiku) ? $0 + $1 : $0 }
        return 1 + (tallHaikuTimes - 1) * tall / contexts.reduce(0, +)
    }
}
