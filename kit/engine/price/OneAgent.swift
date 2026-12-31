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

    /// A stretch of a session's own work: so many usual agents' jobs, each on the context the session holds already, which
    /// every request re-reads where an agent's starts near empty.
    init(_ usual: UsualAgent, times: Double, inContext context: Double, read: Double, at price: ListPrice, requestsAt request: ListPrice, isHour: Bool) {
        let agent = OneAgent(usual, times: times, carried: 0, read: read, at: price, isHour: isHour)
        work = agent.work + times * Self.context(usual, context, at: request)
        (carries, reads) = (0, agent.reads)
    }

    /// What the session's context adds to one job.
    static func context(_ usual: UsualAgent, _ context: Double, at price: ListPrice) -> Double {
        usual.shape.map { $0.requests * max(0, context - $0.first) * price.read / 1_000_000 } ?? 0
    }
}
