import Foundation

/// What Anthropic's list asks for a model's tokens, in dollars for a million of each kind. They are the prices that
/// Claude Code itself reckons a cost with, but for one: a request to Haiku 5.5 on more than 100,000 tokens of context costs five
/// times as much. A turn's sums do not say which requests those were.
///
/// It has two uses. `RoomSpent.swift` books what a workflow's agents spent, because Claude Code says their tokens and no
/// cost, and there Haiku's dearer requests are cents, which stay with the main loop. The engine that estimates work sizes
/// every turn on record with it, and `ModelPrices` counts the dearer requests by the turn's first context and its last. A
/// model that is not in the table has no price, and nothing guesses one.
nonisolated struct ListPrice: Sendable, Equatable {
    var input, written5m, written1h, read, output: Double

    /// The price of a model by its name in full, which can carry a date, as in `claude-haiku-5-5-20261015`.
    init?(of model: String) {
        guard let price = Self.table[model.replacing(/-\d{8}$/, with: "")] else { return nil }
        self = price
    }

    /// The price of a family's newest model in the table: the highest version, which its name ends with.
    static func newest(of family: FanOut.Family) -> ListPrice {
        let names = table.keys.filter { ModelName($0).family == family.rawValue }
        return table[names.max { $0.compare($1, options: .numeric) == .orderedAscending }!]!
    }

    func dollars(for tokens: Run.Tokens) -> Double {
        (Double(tokens.input) * input + Double(tokens.written5m) * written5m + Double(tokens.written1h) * written1h
            + Double(tokens.read) * read + Double(tokens.output) * output) / 1_000_000
    }

    private init(_ input: Double, _ written5m: Double, _ written1h: Double, _ read: Double, _ output: Double) {
        (self.input, self.written5m, self.written1h, self.read, self.output) = (input, written5m, written1h, read, output)
    }

    private static let table: [String: ListPrice] = [
        "claude-fable-5-2": ListPrice(8, 10, 16, 0.2, 40),
        "claude-fable-5-1": ListPrice(10, 12.5, 20, 0.25, 50),
        "claude-opus-5-6": ListPrice(4, 5, 8, 0.2, 20),
        "claude-opus-5-5": ListPrice(4, 5, 8, 0.2, 20),
        "claude-sonnet-5-6": ListPrice(2, 2.5, 4, 0.1, 10),
        "claude-sonnet-5-5": ListPrice(2, 2.5, 4, 0.1, 10),
        "claude-haiku-5-5": ListPrice(0.1, 0.125, 0.2, 0.01, 0.5),
    ]
}
