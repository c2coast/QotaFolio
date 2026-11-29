import Foundation

/// A stretch of time in which the app was running and awake, so it could have asked.
public struct WatchSpan: Hashable, Sendable {
    public let from: Date
    public let to: Date

    public init(from: Date, to: Date) {
        (self.from, self.to) = (from, to)
    }
}
