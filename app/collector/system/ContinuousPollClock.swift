import Foundation

/// The app's one poll clock: the continuous clock, which keeps counting while the Mac sleeps, and the
/// app's clock for the dates the panel shows.
public nonisolated struct ContinuousPollClock: PollClock {
    private let clock: ContinuousClock
    private let epoch: ContinuousClock.Instant
    private let wall: AppClock

    public init(wall: AppClock) {
        let clock = ContinuousClock()
        self.clock = clock
        self.epoch = clock.now
        self.wall = wall
    }

    public func now() -> PollInstant {
        PollInstant(rawValue: epoch.duration(to: clock.now))
    }

    public func wallNow() -> Date {
        wall.now()
    }

    public func wallDate(for instant: PollInstant) -> Date {
        let wall = wallNow()
        let remaining = duration(from: now(), to: instant)
        return wall.addingProjectedInterval(remaining.wallProjectionTimeIntervalValue)
    }

    public func sleep(until deadline: PollInstant, tolerance: Duration?) async throws {
        while true {
            let remaining = duration(from: now(), to: deadline)
            guard remaining > .zero else { return }
            let chunk = min(remaining, .seconds(2_592_000))
            try await clock.sleep(
                until: clock.now.advanced(by: chunk),
                tolerance: tolerance
            )
        }
    }

    public func duration(from start: PollInstant, to end: PollInstant) -> Duration {
        PollingPolicy.saturatingDuration(from: start, to: end)
    }

    public func adding(_ duration: Duration, to instant: PollInstant) -> PollInstant {
        PollingPolicy.saturatingAdding(duration, to: instant)
    }
}
