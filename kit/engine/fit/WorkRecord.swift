import Foundation

/// The person's own record of work over its latest thirty days, as `Recorder.work(since:)` reads it from the store:
/// what Claude Code spent, the agents that finished, and what each account's limits read meanwhile. A projection is
/// worked out from it alone.
///
/// The dollars are Claude Code's list price of the work, which is its unit of work. A person on a subscription pays
/// none of them, so no text says them.
public struct WorkRecord: Sendable, Equatable {
    /// How far back a projection reads.
    public static let window: TimeInterval = 30 * 86400

    /// Oldest first.
    public var spend: [SpentMinute]
    /// By the time they ended, oldest first.
    public var runs: [AgentRun]
    /// Each account's readings, oldest first, one list for each account that was read in that time, of every provider.
    /// The readings say whose they are. Their percents are in tenths where the provider sent tenths, as no other readings
    /// of the app are, because a price learned from tenths wavers less than one learned from whole percents.
    public var readings: [[Reading]]

    public init(spend: [SpentMinute], runs: [AgentRun], readings: [[Reading]]) {
        (self.spend, self.runs, self.readings) = (spend, runs, readings)
    }
}

/// What the sessions on one week spent on one model in one minute.
public struct SpentMinute: Sendable, Equatable {
    /// The minute's start.
    public var at: Date
    /// The reset of the week the sessions ran on. The account is the one whose readings held that reset.
    public var week: ResetTime
    /// The model as Claude Code names it, such as `claude-opus-5-6`.
    public var model: String
    /// May be below zero in one minute, which the next evens out: `Spent.dollars` says why.
    public var dollars: Double

    public init(at: Date, week: ResetTime, model: String, dollars: Double) {
        (self.at, self.week, self.model, self.dollars) = (at, week, model, dollars)
    }
}
