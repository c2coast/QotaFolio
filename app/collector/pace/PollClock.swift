import Foundation

public nonisolated struct PollInstant: Comparable, Hashable, Sendable {
    public let rawValue: Duration

    public init(rawValue: Duration) {
        self.rawValue = rawValue
    }

    public static func < (lhs: PollInstant, rhs: PollInstant) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// The instant `duration` later, at most the last instant the clock can hold.
    public func adding(_ duration: Duration) -> PollInstant {
        PollingPolicy.saturatingAdding(duration, to: self)
    }

    /// The time from this instant to `later`.
    public func duration(to later: PollInstant) -> Duration {
        PollingPolicy.saturatingDuration(from: self, to: later)
    }
}

public nonisolated protocol PollClock: Sendable {
    func now() -> PollInstant
    func wallNow() -> Date
    func sleep(until deadline: PollInstant, tolerance: Duration?) async throws
}

public nonisolated extension Duration {
    var timeIntervalValue: TimeInterval {
        Double(components.seconds) + Double(components.attoseconds) * 1e-18
    }
}
