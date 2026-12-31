import Foundation

/// What a laid-out body of work is likely to take, line by line, worked out from this person's own record before any of it
/// runs. It holds work, by the family of the model that does it, in the engine's unit, and no account and no percent:
/// `EstimateOnAccount` turns it into shares of an account's limits, and `EstimateText` says it.
///
/// The whole engine in one place reads: `takeoff/` is what goes in, `rates/` is what the person's record says of agents and
/// sessions, and how far its past bodies of work and its past estimates fell from what was said of them, `price/` is the arithmetic of a line, and `Estimator` puts
/// the three together. `EstimateScore` says how near all of it comes on a record.
///
/// Before a layout has sizes, `Yardsticks` says what each line is measured against, for whoever writes them.
///
/// An estimate is asked for again in three ways. `Comparison` sets a second layout of the same work beside the first. What is kept of
/// one is a `KeptEstimate`, `EstimateWork` finds the runs that are its work, and `EstimateReading` says it anew while they run.
/// When they have ended it lies beside what they took, which `EstimateAccount` holds. An `EstimateRow` is the two as the app's record keeps them, and the next
/// estimates learn from those whose work was said to be over.
///
/// The app asks all of this in one place: `EstimateAsk` reads a request, and `EstimateDesk` answers it from what the record holds and says what the record is to keep.
public struct Estimate: Sendable {
    public let at: Date
    /// The layout, with the lines that the program added.
    public let takeoff: Takeoff
    /// One for each line, in the layout's order, the added ones last.
    public let lines: [Sized]
    let notCounted: NotCounted
    /// The session that asked, when it is known.
    let session: CallingSession?
    /// What past bodies of work and past estimates say of the level and the range.
    let learned: Learned
    /// How many times the likely figure each of the draws takes.
    let misses: [Double]

    /// The models that do any of it.
    var families: Set<FanOut.Family> { Set(lines.flatMap { ($0.likely ?? [:]).keys }) }

    public struct Sized: Sendable {
        public let line: LineID
        public let basis: Basis
        /// The work of one agent, at the middle count, with everything in it.
        public let one: [FanOut.Family: Double]?
        /// The work of the line at the middle of each number not known yet. Nil when nothing sizes it.
        public let likely: [FanOut.Family: Double]?
        /// Nil with `likely`.
        let spread: Spread?
    }

    /// How a line's work moves with the numbers not known yet: at the lowest of each, at the highest, and in each of the
    /// draws. `drawn` is empty for a line that no such number moves.
    struct Spread: Sendable {
        let low: [FanOut.Family: Double], high: [FanOut.Family: Double]
        let drawn: [FanOut.Family: [Double]]
    }

    /// What a line's figure stands on, or why it has none.
    public enum Basis: Sendable {
        case agents(OnAgents)
        case session(OnRequests)
        case handling(OnHabits)
        case later(rate: Double)
        case none(Missing)
    }

    /// One agent from the ladder.
    public struct OnAgents: Sendable {
        let family: FanOut.Family, effort: FanOut.Effort
        let usual: UsualAgent
        /// The stretch of work that the usual one leans on, when one holds so much of it.
        let oneStretch: Ladder.OneStretch?
        /// One agent worked out from the usual one, at the highest count. Fewer agents may each have more briefs. The level that
        /// past bodies of work set, and what is allowed for a size, are in each of its amounts.
        let given: OneAgent
        /// What it carries and reads adds to one agent, at the middle count.
        let beside: Double
        /// How many usual agents one is taken as at the middle count, and whether its briefs say so, at any count, and not the
        /// layout's own size.
        let times: Double, isFromBriefs: Bool
        /// Whether any of what each reads could be measured.
        let isReadingMeasured: Bool
    }

    /// The session's own work, as so many of its own requests: those that a usual agent makes, times the size.
    public struct OnRequests: Sendable {
        /// Of one usual agent, and what so many of the session's take.
        let usual: Ladder.Requests, usualUnits: Double
        let session: CallingSession
        let size: Takeoff.Size
        /// What is read past what so many requests bring in anyway. What is allowed for the size is in it.
        let reads: Double
        /// The tokens that the work leaves in the session's context, allowed for as the figure is. Nil when no turn says how a context grows.
        let leaves: Double?
        /// Whether any of what it reads could be measured.
        let isReadingMeasured: Bool
    }

    /// What the session does while agents run.
    public struct OnHabits: Sendable {
        let handling: Handling
        /// The model of the session.
        let family: FanOut.Family
        /// At the middle of each number not known yet.
        public let requests: Double
        let launched: [Double]
        let saysBriefs: Bool, saysReports: Bool
    }

    /// Why a line has no figure.
    public enum Missing: Sendable, Equatable {
        /// Fewer than five past agents of the model, or panes, or messages to agents.
        case tooFew(FanOut.Family, of: Kind, shortest: Double)
        /// The layout does not say how large the session's own work is.
        case noSize
        /// The calling session is not known, or its model, its effort or its context is not.
        case noSession
        /// Too few turns of sessions, and too few agents that say their requests.
        case tooFewTurns
        case tooFewAgents

        public enum Kind: Sendable { case agents, panes, messages }
    }

    /// What the figures leave out, besides what the layout says itself.
    struct NotCounted: Sendable {
        /// Paths that nothing could measure, with why.
        let unmeasured: [(path: String, why: NamedFiles.Unmeasured)]
        /// The files under the layout's sources that no line names.
        let unnamed: [String]
        /// What past agents' own agents took, over what those agents took, when no line of the layout holds such agents.
        let nested: Double?
    }
}
