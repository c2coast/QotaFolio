import Foundation

/// What one post of a seat spent since the seat's post before it, in dollars as Claude Code prices the work.
/// The hub makes one from each post it takes and hands it to its host, and the Recorder keeps the one that says a
/// week: the dollars in `spend`, added to the row of their minute, week and model, and each finished agent in
/// `agentRun`. The runs that the post says travel in it, so that a post is one write, and the Recorder keeps those in
/// `run` with a week or without one.
///
/// Claude Code says running totals: the conversation's cost and each agent's cost. A total starts over at a
/// `/clear` and in a new process, and an in-process `/resume` swaps it for the resumed conversation's stored
/// total. So only the rise between two posts of one conversation is spend, and the first post of a seat, or
/// of a conversation, spends nothing. `Room` holds that rule, beside the seat's rows.
///
/// The record keeps the session's week and not an account. An account is found when the record is read, as
/// the one whose readings had that weekly reset at that minute, so an account that is signed in later still
/// gets its earlier spend, and two accounts on one reset minute are left out there.
public nonisolated struct Spent: Sendable, Equatable {
    /// The hub's time at the post.
    public var at: Date
    /// When the session's all-models week resets. Nil for a session that has said no such week, of whose
    /// post the record keeps no dollars and no finished agent.
    public var week: ResetTime?
    /// The dollars, by the model that spent them, as Claude Code names it. An agent's part is under its own
    /// model, and the main loop's part, the conversation's rise less its agents', under the main loop's.
    /// A part may be below zero for one post, because the two totals are read a moment apart, and the next
    /// post evens it out.
    public var dollars: [String: Double]
    /// The agents that this post first says have finished, each with a cost above zero.
    public var finished: [AgentRun]
    /// The turns that this post says in `work`, each whole, with its totals so far.
    public var runs: [Run]

    public init(at: Date, week: ResetTime?, dollars: [String: Double], finished: [AgentRun], runs: [Run] = []) {
        self.at = at
        self.week = week
        self.dollars = dollars
        self.finished = finished
        self.runs = runs
    }

    /// Whether there is nothing to keep.
    public var isEmpty: Bool { dollars.isEmpty && finished.isEmpty && runs.isEmpty }
}

/// One finished agent: the cost of its run is what a launch of agents like it is judged by. An agent that is
/// resumed and finishes again says a later end and a larger cost under the same id, and the record keeps the
/// run that ended first, whose cost and time belong together.
public nonisolated struct AgentRun: Sendable, Equatable {
    /// Claude Code's id of the agent.
    public var agent: String
    /// The model of its last request, as Claude Code names it.
    public var model: String
    /// The effort that went on the wire with its last request, when Claude Code says one.
    public var effort: String?
    public var startedAt: Date
    public var endedAt: Date
    /// What it cost from its start, in dollars.
    public var dollars: Double

    public init(agent: String, model: String, effort: String?, startedAt: Date, endedAt: Date, dollars: Double) {
        self.agent = agent
        self.model = model
        self.effort = effort
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.dollars = dollars
    }
}
