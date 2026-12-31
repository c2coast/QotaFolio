import Foundation

/// The models of a record by their ids, each read once: its family, and what a turn of it took in the engine's unit of
/// work, which is a dollar at the list's price. No text says that unit. `PointsTaken` turns it into percent.
struct ModelPrices {
    private var models: [String: (family: FanOut.Family, price: ListPrice?)] = [:]
    private var latest: [FanOut.Family: ListPrice] = [:]

    /// `ids`: the models of a record, in the order they were used, and each as often as it likes.
    init(_ ids: some Sequence<String>) {
        for id in ids {
            // A model of anybody else has no family, whatever its name holds.
            if models[id] == nil, id.hasPrefix("claude-"), let family = FanOut.Family(rawValue: ModelName(id).family) {
                models[id] = (family, ListPrice(of: "claude-" + ModelName(id).short))
            }
            if let model = models[id], let price = model.price { latest[model.family] = price }
        }
    }

    /// The models of the two tables that say what agents and sessions did.
    init(_ runs: [Run], _ rows: [AgentRun]) {
        self.init((runs.map { ($0.endedAt, $0.model) } + rows.map { ($0.endedAt, $0.model) }).sorted { $0.0 < $1.0 }.map(\.1))
    }

    func family(of id: String) -> FanOut.Family? { models[id]?.family }

    /// The price of a family's work: that of its latest model on record that has one, or else of its newest in the list.
    func price(of family: FanOut.Family) -> ListPrice { latest[family] ?? ListPrice.newest(of: family) }

    /// The price of a session's model. One too new for the list takes its family's.
    func price(of session: CallingSession) -> ListPrice {
        ListPrice(of: "claude-" + ModelName(session.model).short) ?? price(of: session.family)
    }

    /// The price of the requests that a session makes from now on, on the context it holds.
    func requestPrice(of session: CallingSession) -> ListPrice {
        let price = price(of: session)
        return session.family == .haiku && session.context > ListPrice.tallHaiku ? price * ListPrice.tallHaikuTimes : price
    }

    /// The units a turn took. Nil for a model with no price yet.
    func units(of run: Run) -> Double? {
        guard let model = models[run.model], let price = model.price else { return nil }
        return price.dollars(for: run.tokens) * (model.family == .haiku ? ListPrice.tallHaikuRise(run) : 1)
    }
}

/// The session that asks, as it stands now.
public struct CallingSession: Sendable, Equatable {
    /// The model as Claude Code names it, such as `claude-opus-5-6`.
    public let model: String
    public let effort: FanOut.Effort
    /// The tokens of context that each of its requests re-reads now.
    public let context: Int
    let family: FanOut.Family

    /// Nil for a model of no family that has a price.
    public init?(model: String, effort: FanOut.Effort, context: Int) {
        guard let family = FanOut.Family(rawValue: ModelName(model).family), context >= 0 else { return nil }
        (self.model, self.effort, self.context, self.family) = (model, effort, context, family)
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

    static func * (price: ListPrice, times: Double) -> ListPrice {
        var price = price
        price.input *= times
        price.written5m *= times
        price.written1h *= times
        price.read *= times
        price.output *= times
        return price
    }
}
