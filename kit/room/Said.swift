import Foundation

/// What a Claude Code session says to the Room: `POST /v1/session`. The mod sends it, the hub decodes
/// it, and `Room.take` keeps it. The mod's side of the same shape is `Statement` in `plugin/mod/statement.ts`.
/// `RoomContractTests` holds the two together: it takes the posts the mod recorded, in
/// `recordings/room/three-levels/posts.jsonl`, and reads the Room's text after them.
///
/// It is read leniently, because the mod and the app need not be one build. A field the reader does not
/// know is ignored. A word it does not know reads as `unknown`. A missing optional field is nil. Every
/// time is milliseconds since 1970 on the Mac's clock.
public nonisolated struct SessionPost: Decodable, Sendable, Equatable {
    public var session: SessionSaid
    /// The agents that changed since the session's last post that the app answered, each whole.
    public var agents: [AgentSaid]
}

public nonisolated struct SessionSaid: Decodable, Sendable, Equatable {
    public var id: String
    /// What the person calls the session.
    public var name: String?
    public var cwd: String?
    public var claudeCode: String?
    public var plugin: String?
    /// Set only by a teammate in a pane of its own: its lead's session id.
    public var lead: String?
    /// Set only by a teammate in a pane of its own: its own name in the team.
    public var member: String?
}

/// One agent's statement, whole. `lines` left out means the lines are as they were.
public nonisolated struct AgentSaid: Decodable, Sendable, Equatable {
    /// Claude Code's agent id. The main loop is `main`.
    public var id: String
    public var kind: Kind
    /// The agent that launched it: `main` or nil for the main loop's own.
    public var parent: String?
    public var name: String?
    public var description: String?
    public var type: String?
    public var model: String?
    public var effort: String?
    public var context: Context?
    public var status: Status
    public var doing: Doing?
    public var startedAt: Int64
    public var endedAt: Int64?
    /// Why it failed or stopped, in words.
    public var failure: String?
    /// The final answer, whole.
    public var answer: String?
    /// The last 100 lines, oldest first.
    public var lines: [Line]?

    public enum Kind: String, Sendable, LenientWord { case main, subagent, teammate, pane, unknown }

    public enum Status: String, Sendable, LenientWord {
        case running, waiting, idle, finished, failed, stopped, unknown

        /// Finished, failed or stopped: the agent does nothing more.
        public var ended: Bool { self == .finished || self == .failed || self == .stopped }
    }

    public struct Context: Decodable, Sendable, Equatable {
        public var tokens: Int?
        public var window: Int?
    }

    public struct Doing: Decodable, Sendable, Equatable {
        public var phase: Phase
        /// When the phase began.
        public var since: Int64
        /// Set in `composing` and `tool`.
        public var tool: Tool?
        /// Set in `writing`: the first 160 characters of the block in progress, and its last 400.
        public var writing: Writing?
    }

    /// The old mod's phases.
    public enum Phase: String, Sendable, LenientWord {
        case calling, thinking, writing, composing, tool, waiting, compacting, idle, ended, unknown
    }

    public struct Tool: Decodable, Sendable, Equatable {
        public var name: String
        public var caption: String?
        /// How many other tools run beside it.
        public var others: Int?
    }

    public struct Writing: Decodable, Sendable, Equatable {
        public var head: String?
        public var tail: String?
    }
}

/// One line of an agent's transcript, as the mod reduced it.
public nonisolated struct Line: Decodable, Sendable, Equatable {
    public var t: Int64
    public var what: What

    public enum What: Sendable, Equatable {
        /// The first 400 characters of a text block, cut at its last sentence end.
        case said(String)
        /// A tool that ran: its caption, and a count or a status, never output.
        case ran(tool: String, caption: String?, result: String?, ok: Bool?, ms: Int64?)
        /// An agent this one launched, by its id, with its description or else its name.
        case launched(agent: String, text: String?)
        /// An agent of its own that ended, with the failure's reason or the answer's first sentence.
        case ended(agent: String, status: AgentSaid.Status, text: String?)
        case message(from: String?, text: String?)
        /// Its context compacted, in tokens.
        case compacted(before: Int?, after: Int?)
        /// A kind this reader does not know. It prints as its text.
        case other(String?)
    }

    private enum Key: String, CodingKey { case t, kind, text, tool, result, ok, ms, agent, status, from, before, after }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        t = try c.decode(Int64.self, forKey: .t)
        let text = try c.decodeIfPresent(String.self, forKey: .text)
        let agent = try c.decodeIfPresent(String.self, forKey: .agent)
        switch try c.decode(String.self, forKey: .kind) {
        case "said":
            what = .said(text ?? "")
        case "ran":
            what = .ran(
                tool: try c.decodeIfPresent(String.self, forKey: .tool) ?? "a tool",
                caption: text,
                result: try c.decodeIfPresent(String.self, forKey: .result),
                ok: try c.decodeIfPresent(Bool.self, forKey: .ok),
                ms: try c.decodeIfPresent(Double.self, forKey: .ms).map { Int64($0) })
        case "launched" where agent != nil:
            what = .launched(agent: agent ?? "", text: text)
        case "ended" where agent != nil:
            what = .ended(
                agent: agent ?? "",
                status: try c.decodeIfPresent(AgentSaid.Status.self, forKey: .status) ?? .unknown,
                text: text)
        case "message":
            what = .message(from: try c.decodeIfPresent(String.self, forKey: .from), text: text)
        case "compacted":
            what = .compacted(
                before: try c.decodeIfPresent(Int.self, forKey: .before),
                after: try c.decodeIfPresent(Int.self, forKey: .after))
        default:
            what = .other(text)
        }
    }
}

/// A word of the protocol that reads as `unknown` when this reader does not know it.
public protocol LenientWord: RawRepresentable, Decodable where RawValue == String {
    static var unknown: Self { get }
}

extension LenientWord {
    public init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }
}
