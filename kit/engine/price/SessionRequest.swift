import Foundation

/// One request of a session, in the engine's unit of work. It re-reads the whole context, writes to the cache what came in since
/// the one before it, and says something. All that a session does is so many of these: `Handling` counts those it makes while
/// agents run, and `OwnRequests` those of a piece of work that it does itself.
struct SessionRequest: Sendable {
    /// The tokens of context that each request re-reads, and those that it writes to the cache.
    let context: Double, written: Double
    let units: Double
    private let read: Double, write: Double, output: Double

    init(_ turns: SessionHabits.Turns, onContext context: Double, at price: ListPrice) {
        (self.context, written) = (context, turns.written)
        (read, output) = (price.read / 1_000_000, price.output / 1_000_000)
        write = (turns.isHour ? price.written1h : price.written5m) / 1_000_000
        units = context * read + turns.written * write + turns.output * output
    }

    /// What it takes only to re-read the context.
    var rereading: Double { context * read }

    func saying(_ tokens: Double) -> Double { tokens * output }

    /// Tokens that come in over so many requests: written once, and read again by half of them, because they arrive half-way.
    func taking(in tokens: Double, over requests: Double) -> Double { tokens * write + tokens * requests / 2 * read }
}

/// Work that a session does itself, as so many of its own requests.
struct OwnRequests: Sendable {
    let work: Double
    /// The tokens it reads past those that so many requests write to the cache anyway, and what they take.
    let readPast: Double, reads: Double

    /// `read`: the tokens of what the layout says it reads.
    init(_ count: Double, of request: SessionRequest, read: Double) {
        work = count * request.units
        readPast = min(max(0, read - count * request.written), OneAgent.mostTokens)
        reads = request.taking(in: readPast, over: count)
    }
}
