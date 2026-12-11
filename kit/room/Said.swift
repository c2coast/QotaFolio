import Foundation

/// What a Claude Code session says to the Room: `POST /v1/session`. The mod sends it, the hub decodes
/// it, and `Room.take` keeps it. The mod's side of the same shape is `Statement` in `plugin/mod/statement.ts`.
/// `RoomContractTests` holds the two together: it takes the posts the mod recorded, in
/// `recordings/room/three-levels/posts.jsonl`, and reads the Room's text after them.
///
/// It is read leniently, because the mod and the app need not be one build. A field the reader does not
/// know is ignored. A word it does not know reads as `unknown`. A missing optional field is nil. Every
/// time is milliseconds since 1970 on the Mac's clock.
///
/// Its numbers are held strictly, because any process of this user can post: a time is from 1970 to the
/// year 2100 and a count from 0 to a thousand million, or the post does not decode. So no arithmetic the
/// Room does on them overflows, which would end the app.
///
/// The session may carry `limits`: the plan's limits as Claude Code last read them from an answer's headers,
/// each a kind and its reset as an ISO time. Left out, the session's limits are not known. `SessionWeek` says
/// what the app takes from them, and a reset that is not a time from 1970 to the year 2100 fails the post.
public nonisolated struct SessionPost: Decodable, Sendable, Equatable {
    public var session: SessionSaid
    /// The agents that changed since the session's last post that the app answered, each whole.
    public var agents: [AgentSaid]
    /// The rows of `agents` that did not decode, in order: each is left out of `agents`.
    public var refused: [Refused] = []

    /// A row that did not decode: its id when that reads as a string, and why, in one line.
    public struct Refused: Sendable, Equatable {
        public var id: String?
        public var why: String

        public init(id: String?, why: String) {
            (self.id, self.why) = (id, why)
        }
    }

    private enum Key: String, CodingKey { case session, agents }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        session = try c.decode(SessionSaid.self, forKey: .session)
        agents = []
        for row in try c.decode([Row].self, forKey: .agents) {
            switch row {
            case .said(let agent): agents.append(agent)
            case .refused(let row): refused.append(row)
            }
        }
    }

    /// One element of `agents`, which always decodes: as the agent it says, or as why it does not read.
    private enum Row: Decodable {
        case said(AgentSaid)
        case refused(Refused)

        private enum Key: String, CodingKey { case id }

        init(from decoder: any Decoder) {
            do {
                self = .said(try AgentSaid(from: decoder))
            } catch {
                let id = try? decoder.container(keyedBy: Key.self).decode(String.self, forKey: .id)
                self = .refused(Refused(id: id, why: SessionPost.reason(error)))
            }
        }
    }

    /// What in a post or a row did not decode, in one line: where, and why.
    public static func reason(_ error: any Error) -> String {
        guard let error = error as? DecodingError else { return "it is not JSON." }
        let context: DecodingError.Context? = switch error {
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .keyNotFound(_, let c), .dataCorrupted(let c): c
        @unknown default: nil
        }
        guard let context else { return "it is not a session." }
        let at = context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        return (at.isEmpty ? "" : "at \(at), ") + context.debugDescription
    }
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
    /// The plan's limits as Claude Code last read them, once an answer carried them.
    public var limits: [LimitSaid]?
}

/// One limit of the plan a session runs on, as Claude Code names it: its kind, such as `five_hour` or
/// `seven_day`, and when it resets. A kind this reader does not know is carried and not used.
public nonisolated struct LimitSaid: Decodable, Sendable, Equatable {
    public var kind: String
    public var resetsAt: Date

    public init(kind: String, resetsAt: Date) {
        (self.kind, self.resetsAt) = (kind, resetsAt)
    }

    private enum Key: String, CodingKey { case kind, resetsAt }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        kind = try c.decode(String.self, forKey: .kind)
        let sent = try c.decode(String.self, forKey: .resetsAt)
        guard let time = SessionWeek.time(sent) else {
            throw DecodingError.dataCorruptedError(forKey: .resetsAt, in: c, debugDescription: "\(sent) is not an ISO time from 1970 to the year 2100.")
        }
        resetsAt = time
    }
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

        private enum Key: String, CodingKey { case tokens, window }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            tokens = try c.countIfPresent(.tokens)
            window = try c.countIfPresent(.window)
        }
    }

    public struct Doing: Decodable, Sendable, Equatable {
        public var phase: Phase
        /// When the phase began.
        public var since: Int64
        /// Set in `composing` and `tool`.
        public var tool: Tool?
        /// Set in `writing`: the first 160 characters of the block in progress, and its last 400.
        public var writing: Writing?

        private enum Key: String, CodingKey { case phase, since, tool, writing }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            phase = try c.decode(Phase.self, forKey: .phase)
            since = try c.time(.since)
            tool = try c.decodeIfPresent(Tool.self, forKey: .tool)
            writing = try c.decodeIfPresent(Writing.self, forKey: .writing)
        }
    }

    public enum Phase: String, Sendable, LenientWord {
        case calling, thinking, writing, composing, tool, waiting, compacting, idle, ended, unknown
    }

    public struct Tool: Decodable, Sendable, Equatable {
        public var name: String
        public var caption: String?
        /// How many other tools run beside it.
        public var others: Int?

        private enum Key: String, CodingKey { case name, caption, others }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            name = try c.decode(String.self, forKey: .name)
            caption = try c.decodeIfPresent(String.self, forKey: .caption)
            others = try c.countIfPresent(.others)
        }
    }

    public struct Writing: Decodable, Sendable, Equatable {
        public var head: String?
        public var tail: String?
    }
}

extension AgentSaid {
    private enum Key: String, CodingKey {
        case id, kind, parent, name, description, type, model, effort, context, status, doing, startedAt, endedAt, failure, lines
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let text = { (key: Key) in try c.decodeIfPresent(String.self, forKey: key) }
        self.init(
            id: try c.decode(String.self, forKey: .id), kind: try c.decode(Kind.self, forKey: .kind), parent: try text(.parent),
            name: try text(.name), description: try text(.description), type: try text(.type), model: try text(.model),
            effort: try text(.effort), context: try c.decodeIfPresent(Context.self, forKey: .context),
            status: try c.decode(Status.self, forKey: .status), doing: try c.decodeIfPresent(Doing.self, forKey: .doing),
            startedAt: try c.time(.startedAt), endedAt: try c.timeIfPresent(.endedAt), failure: try text(.failure),
            lines: try c.decodeIfPresent([Line].self, forKey: .lines))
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
        /// An agent this one launched, by its id, with its description, else its name, type or id.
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
        t = try c.time(.t)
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
                ms: try c.timeIfPresent(.ms))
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
            what = .compacted(before: try c.countIfPresent(.before), after: try c.countIfPresent(.after))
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

private extension KeyedDecodingContainer {
    /// A time in milliseconds since 1970, or a length of time: from 0 to 1 January 2100. A fraction is dropped.
    func time(_ key: Key) throws -> Int64 {
        let n = try decode(Double.self, forKey: key)
        guard n >= 0, n <= 4_102_444_800_000 else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "\(n) is not a time from 1970 to the year 2100 in milliseconds.")
        }
        return Int64(n)
    }

    func timeIfPresent(_ key: Key) throws -> Int64? {
        try contains(key) && !decodeNil(forKey: key) ? time(key) : nil
    }

    /// A count of tokens or of tools: from 0 to a thousand million.
    func countIfPresent(_ key: Key) throws -> Int? {
        guard let n = try decodeIfPresent(Int.self, forKey: key) else { return nil }
        guard n >= 0, n <= 1_000_000_000 else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "\(n) is not a count from 0 to a thousand million.")
        }
        return n
    }
}
