import Foundation

/// One turn of one loop: what a session's main loop or an agent did from what woke it until it stopped. The app keeps a
/// row for each, so that a person's own rates can be learned from his agents: what one starts on, what a step of it takes and
/// what its report takes. `AgentTurns` puts an agent's turns together. An agent's launch is its first turn, a lead that
/// writes to it again is another, and a person's prompt to a session is a turn of the main loop.
///
/// `Room` makes each from what a post says in `work`, by the rule at the head of `RoomRuns.swift`, and the Recorder keeps
/// it in the table `run`, one column for each value here. It names no account, and of a brief it holds the length alone.
/// The one thing a person can read in it is `type`, the name of an agent's file.
public nonisolated struct Run: Sendable, Equatable {
    /// Claude Code's id of the turn, which every event of the turn carries.
    public var turn: String
    /// Claude Code's id of the agent. For a main loop, its conversation's id.
    public var agent: String
    /// The conversation it ran in.
    public var conversation: String
    /// The `agent` of the loop that launched it. Nil for a person's own session.
    public var parent: String?
    public var kind: Kind
    /// The agent type.
    public var type: String?
    /// The workflow run's id, for a workflow's agent.
    public var workflow: String?
    /// Whether the launch went on without waiting for it.
    public var background: Bool?
    /// What woke it.
    public var opened: Opened?
    /// Whether the mod heard the turn from its first request.
    public var whole: Bool
    /// The model and the effort of its last request, as Claude Code names them.
    public var model: String
    public var effort: String?
    public var startedAt: Date
    /// The last moment heard of it: its end, or its last request's.
    public var endedAt: Date
    /// How it ended. Nil while it runs, and for good when nobody heard its end.
    public var outcome: Outcome?
    /// The requests answered.
    public var requests: Int
    /// The tokens of context at the first answered request and at the last: input, cache writes and cache reads.
    public var first: Int
    public var last: Int
    /// What it took, summed over its requests.
    public var tokens: Tokens
    /// The tool calls that its requests asked for: those that Claude Code runs, and none that the provider runs inside a request.
    /// This and the two below are nil in a turn that an older plugin said, and in a row from before the table had them.
    public var steps: Int?
    /// The tokens that its first answered request read from the cache: the part of `first` that was shared and not paid anew.
    public var firstRead: Int?
    /// The tokens that the model wrote in its last answered request, which in an agent's turn is its report.
    public var lastOutput: Int?
    /// The length of the report that an agent's turn gave back. A length is in UTF-16 units, which is how the mod counts.
    public var answerChars: Int?
    /// How many requests the launching loop had begun when this turn began, the one that launched it included, and when it
    /// ended, as one copy of the mod counts them.
    public var parentAtStart: Int?
    public var parentAtEnd: Int?
    /// The length of what a launch asked. Only an agent's launch has one.
    public var briefChars: Int?

    /// A session's main loop, an agent of its process, an agent of a workflow, a teammate in its lead's process, and a
    /// teammate in a pane, which is a process of its own.
    public enum Kind: String, Sendable, LenientWord { case main, subagent, workflow, teammate, pane, unknown }

    /// A launch, a message to an agent that had stopped, a notice that a task or an agent ended, and a person's prompt. The mod
    /// reads the word from the text that opened the turn, so `person` is any prompt in no envelope, also a schedule's, a
    /// plugin's and one that Claude Code writes itself.
    public enum Opened: String, Sendable, LenientWord { case launch, message, report, person, unknown }

    public enum Outcome: String, Sendable, LenientWord { case answer, aborted, refusal, error, unknown }

    /// Tokens, by the kinds that have a price each: read afresh, written to the cache for five minutes and for an hour, read
    /// from the cache, and written by the model.
    public struct Tokens: Sendable, Equatable {
        public var input, written5m, written1h, read, output: Int

        public init(input: Int, written5m: Int, written1h: Int, read: Int, output: Int) {
            (self.input, self.written5m, self.written1h, self.read, self.output) = (input, written5m, written1h, read, output)
        }
    }

    public init(
        turn: String, agent: String, conversation: String, parent: String?, kind: Kind, type: String?, workflow: String?,
        background: Bool?, opened: Opened?, whole: Bool, model: String, effort: String?, startedAt: Date, endedAt: Date,
        outcome: Outcome?, requests: Int, first: Int, last: Int, tokens: Tokens, steps: Int?, firstRead: Int?, lastOutput: Int?,
        answerChars: Int?, parentAtStart: Int?, parentAtEnd: Int?, briefChars: Int?
    ) {
        (self.turn, self.agent, self.conversation, self.parent, self.kind) = (turn, agent, conversation, parent, kind)
        (self.type, self.workflow, self.background, self.opened, self.whole) = (type, workflow, background, opened, whole)
        (self.model, self.effort, self.startedAt, self.endedAt, self.outcome) = (model, effort, startedAt, endedAt, outcome)
        (self.requests, self.first, self.last, self.tokens, self.answerChars) = (requests, first, last, tokens, answerChars)
        (self.steps, self.firstRead, self.lastOutput) = (steps, firstRead, lastOutput)
        (self.parentAtStart, self.parentAtEnd, self.briefChars) = (parentAtStart, parentAtEnd, briefChars)
    }
}
