import Foundation

/// The wait before a sign-in may be tried again, as a rate limit's step counts it down.
public nonisolated struct RetryCountdown: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case waiting(remainingSeconds: Int64)
        case eligible
    }

    /// The instant the gate opens, or nil for a rate limit that named no deadline (immediately eligible).
    /// It arrives already absolute from the client that read the 429, so this type stores it and never derives it.
    public let deadline: ContinuousClock.Instant?

    public init(deadline: ContinuousClock.Instant?) {
        self.deadline = deadline
    }

    public func state(at now: ContinuousClock.Instant) -> State {
        guard let deadline else { return .eligible }
        let remaining = now.duration(to: deadline)
        guard remaining > .zero else { return .eligible }
        // To the whole second above, so the gate never says a second fewer than is left. `RetryAfter` holds a wait to a
        // year, so there is room for the second.
        let (seconds, attoseconds) = remaining.components
        return .waiting(remainingSeconds: seconds + (attoseconds > 0 ? 1 : 0))
    }

    public func isEnabled(at now: ContinuousClock.Instant) -> Bool {
        state(at: now) == .eligible
    }

    public func remainingText(at now: ContinuousClock.Instant) -> String? {
        guard case .waiting(let remainingSeconds) = state(at: now) else {
            return nil
        }
        let minutes = remainingSeconds / 60
        let seconds = remainingSeconds % 60
        if minutes > 0 {
            return "You can try again in \(minutes.formatted())m \(seconds.formatted())s"
        }
        return "You can try again in \(seconds.formatted())s"
    }
}
