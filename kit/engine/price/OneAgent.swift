import Foundation

/// What one agent of a line takes, worked out from a usual one: so many times its size, and what it is given beside. All of
/// it is in the engine's unit of work.
///
/// A conversation is written to the cache once and read again by every later request, so what an agent carries from its
/// start costs one write and a read for each request after the first. What it reads as it works is taken to arrive
/// half-way, and only what is past a usual agent's own growth counts, because the usual size holds the usual reading.
struct OneAgent: Sendable {
    /// The usual agent, so many times.
    let work: Double
    /// Zero when it carries or reads nothing, or reads no more than a usual agent. Nil when it does and no record says how
    /// many requests such an agent makes.
    let carries: Double?, reads: Double?

    var whole: Double { work + (carries ?? 0) + (reads ?? 0) }
    /// What it is given beside its brief, as far as it is known.
    var beside: Double { (carries ?? 0) + (reads ?? 0) }

    /// The most tokens of either that count: a context holds no more.
    static let mostTokens = 200_000.0

    /// - `carried` and `read`: tokens.
    /// - `isHour`: whether this person's agents write to the cache for an hour.
    init(_ usual: UsualAgent, times: Double, carried: Double, read: Double, at price: ListPrice, isHour: Bool) {
        let write = (isHour ? price.written1h : price.written5m) / 1_000_000, again = price.read / 1_000_000
        let requests = usual.shape.map { times * $0.requests }
        work = times * usual.units
        carries = carried == 0 ? 0 : requests.map { requests in
            let tokens = min(carried, Self.mostTokens)
            return tokens * write + max(0, requests - 1) * tokens * again
        }
        reads = read == 0 ? 0 : requests.map { requests in
            let tokens = min(max(0, read - times * max(0, usual.shape!.growth)), Self.mostTokens)
            return tokens * write + requests / 2 * tokens * again
        }
    }
}
