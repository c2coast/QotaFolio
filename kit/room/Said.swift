import Foundation

/// What a Claude Code session says to the Room. The mod sends it, the hub decodes it, and `Room.take` keeps it. The
/// mod's side of the shape is `Statement` in `plugin/mod/statement.ts`. `RoomContractTests` holds the two together:
/// it takes the posts the mod recorded in `recordings/room/` and reads the Room's text after them.
///
/// The app reads one protocol, 2: `POST /v2/session`. The post says the whole Room: `agents` holds the main loop,
/// `main`, and every agent in Claude Code's list, each row whole. The seat becomes what the post says. A post of
/// protocol 1, `POST /v1/session`, which the plugin sent before 1.2.0, is answered 410 and changes nothing.
///
/// - A row the post does not name leaves at once, unless that agent had ended: then it stays until ten minutes after
///   its `endedAt`, because the Deck's cards show an ended agent that long and Claude Code's list forgets it sooner.
/// - A row's `text` is how many times its lines have changed. Left out, it is 0. The mod sends a row's `lines` in the
///   post that first says a change of them, and leaves them out otherwise: the app then keeps the lines it holds for
///   that agent. When the count those lines came with is not the row's `text`, as after a post that failed, the app's
///   restart or a copy of the mod loaded again, the answer names the agent's id in `want`, and the mod's next post
///   carries its `lines` with its `text`. An agent the seat holds no row for counts 0 with no lines. A row whose
///   `text` is 0 has no lines of its own, as from a copy of the mod loaded again: the app keeps what it holds.
/// - A row whose status has ended and that says no `endedAt` takes the one the seat held, else the post's time.
/// - `session.loaded` is when the posting copy of the mod started. After a reload two copies post for a while, and
///   the seat has one writer, the newest: a post whose `loaded` is older than the seat's, or says none when the
///   seat's does, changes nothing. Only its `work` is taken, because the older copy heard those turns begin.
/// - The answer is JSON. `want`, always, is a list of ids. `refused`, only when a row was skipped, lists each as
///   `{"id": <its id, or null>, "why": <one line>}`. `older`, only for a post from an older copy, is `true`. `work`, only
///   for a post that carries `work`, is `true`.
///
/// A post is read leniently, because the mod and the app need not be one build. A field the reader does not know is
/// ignored. A word it does not know reads as `unknown`. A missing optional field is nil. Every time is milliseconds
/// since 1970 on the Mac's clock.
///
/// Each row of `agents` is decoded on its own. A row that does not read changes nothing, so the agent it names
/// keeps the row the seat held. It is skipped, named in `refused` and in the
/// answer, and the hub tells its host why. The whole post is refused, with 400, only when it is not JSON, its
/// `session` does not read, or `agents` is not a list.
///
/// Its numbers are held strictly, because any process of this user can post: a time is from 1970 to the year 2100
/// and a count from 0 to a thousand million, or the row, or for the session's own numbers the post, does not
/// decode. So no arithmetic the Room does on them overflows, which would end the app.
///
/// The session may carry `limits`: the plan's limits as Claude Code last read them from an answer's headers, each a
/// kind and its reset as an ISO time. Left out, the session's limits are not known. `SessionWeek` says what the app
/// takes from them, and a reset that is not a time from 1970 to the year 2100 fails the post.
///
/// The session may carry `focus`: whether its terminal pane has the focus, `focused` or `blurred`, as Claude Code
/// tells the mod. Left out, it is not known, as on a build of Claude Code before 2.1.333, which does not say.
///
/// The session may carry `cost`, the dollars its present conversation has spent as Claude Code prices them, and with it
/// `conversation`, that conversation's id, which changes at a `/clear` and a `/resume`. A row of `agents` may carry
/// `cost`, the dollars that agent has spent from its start. Each is a running total that `Room` turns into what a post
/// spent. A cost that is not a number from 0 to a million, and a conversation that is not a string, read as not said and
/// refuse nothing, because the record must never cost the Room a post.
///
/// A row may carry `resumed`, true for an agent that this copy of the mod heard Claude Code resume. Claude Code gives such an
/// agent a new start and its whole past cost, so its start says nothing of when it began to spend. Left out, or no
/// boolean, it is not known.
///
/// A post may carry `work` beside `session` and `agents`: a list, with one entry for each turn that has had at least one
/// request answered and has changed since the app last took it. `Run` says what a turn is and what each field means:
///
///     {"turn": "t1", "agent": "a00f", "conversation": "c1", "parent": "main", "kind": "subagent", "type": "general-purpose",
///      "workflow": null, "background": false, "opened": "launch", "whole": true, "model": "claude-opus-5-6", "effort": "high",
///      "startedAt": 1798657239461, "endedAt": 1798657261000, "outcome": "answer", "requests": 12, "first": 18234, "last": 64211,
///      "input": 120, "written5m": 0, "written1h": 46000, "read": 512000, "output": 3400, "steps": 14, "firstRead": 17100,
///      "lastOutput": 900, "answerChars": 4100, "parentAtStart": 31, "parentAtEnd": 31, "briefChars": 5200}
///
/// - An entry is whole in itself: the turn's totals so far, never a difference. So the app keeps no memory of what a post
///   said before, and the mod says an entry again until an answer holds `"work": true`, which is the answer to every post
///   that carries `work`, an older copy's too. An answer without it is from an app that does not know the field.
/// - `agent` and `parent` say `main` for the session's main loop.
/// - A copy of the mod from before `steps`, `firstRead` and `lastOutput` leaves them out, and its entry reads as any other.
/// - `briefChars` is the length of what an agent's launch asked, in UTF-16 units. No text of a brief is in `work`, and
///   nothing worked out from its words. An entry whose `opened` is not `launch` has no length. A launch that no tool call
///   made, as a command that runs as a fork, has none either, because its text is what a person typed. Nor has a main loop,
///   but in a teammate's own process: a pane's first turn is `opened` launch, and its brief is what its lead wrote.
/// - An entry that does not read is skipped, and refuses nothing. The answer does not name it, and the hub tells its host
///   why. An id or a name but `type` is from 1 to 200 UTF-16 units.
///   Times and counts are held as above, but for the five sums of tokens, which go to a million million: a long turn reads
///   its whole context at each request. A `work` that is no list reads as not said.
/// - `RoomRuns.swift` says what Kit makes of an entry.
public nonisolated struct SessionPost: Decodable, Sendable, Equatable {
    public var session: SessionSaid
    /// Every agent of the session, each whole.
    public var agents: [AgentSaid]
    /// The rows of `agents` that did not decode, in order: each is left out of `agents`.
    public var refused: [Refused] = []
    /// The turns that the post says, those that read. Nil when it carries no `work`.
    public var work: [TurnSaid]?
    /// The entries of `work` that did not decode, in order, each by its agent's id. The answer to the post names none.
    public var refusedWork: [Refused] = []

    /// A row or an entry that did not decode: its agent's id when that reads, and why, in one line.
    public struct Refused: Sendable, Equatable {
        public var id: String?
        public var why: String

        public init(id: String?, why: String) {
            (self.id, self.why) = (id, why)
        }
    }

    private enum Key: String, CodingKey { case session, agents, work }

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
        if let list = try? c.decodeIfPresent(TurnSaid.List.self, forKey: .work) {
            (work, refusedWork) = (list.turns, list.refused)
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

public nonisolated struct SessionSaid: Sendable, Equatable {
    public var id: String
    /// What the person calls the session.
    public var name: String?
    public var cwd: String?
    public var claudeCode: String?
    public var plugin: String?
    /// Set only for a teammate in a pane of its own, by the hub from the teammate's command line, `--agent-id`: its id in
    /// its team, `<name>@<team>`, which is the id its lead's post gives its row. The lead's session id is no key for it:
    /// Claude Code changes that id at a `/clear` and tells a mod nothing.
    public var teammate: String?
    /// The plan's limits as Claude Code last read them, once an answer carried them.
    public var limits: [LimitSaid]?
    /// Whether the session's terminal pane has the focus. Nil when the session does not say.
    public var focus: Focus?
    /// When the copy of the mod that posts started.
    public var loaded: Int64?
    /// The dollars the present conversation has spent, as Claude Code says them at the post.
    public var cost: Double?
    /// The present conversation's id, which Claude Code changes at a `/clear` and a `/resume`.
    public var conversation: String?
    /// The Claude Code process that posts, as the kernel says it. The hub sets it, and a post never does: any process
    /// of this user can post. Nil when the kernel gave no start.
    public var process: ProcessStamp?
}

extension SessionSaid: Decodable {
    private enum Key: String, CodingKey { case id, name, cwd, claudeCode, plugin, teammate, limits, focus, loaded, cost, conversation }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let text = { (key: Key) in try c.decodeIfPresent(String.self, forKey: key) }
        id = try c.decode(String.self, forKey: .id)
        (name, cwd, claudeCode, plugin, teammate) = (try text(.name), try text(.cwd), try text(.claudeCode), try text(.plugin), try text(.teammate))
        limits = try c.decodeIfPresent([LimitSaid].self, forKey: .limits)
        focus = try c.decodeIfPresent(Focus.self, forKey: .focus)
        loaded = try c.timeIfPresent(.loaded)
        cost = c.dollarsIfSaid(.cost)
        conversation = (try? c.decodeIfPresent(String.self, forKey: .conversation)) ?? nil
    }
}

/// Whether a terminal pane has the focus, as Claude Code tells a mod: the engine's state `focus`.
public nonisolated enum Focus: String, Sendable, LenientWord { case focused, blurred, unknown }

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
    /// How many times its lines have changed. Left out, it is 0.
    public var text: Int?
    /// The last 100 lines, oldest first.
    public var lines: [Line]?
    /// The dollars it has spent from its start, as Claude Code says them. A teammate in a pane of its own says none.
    public var cost: Double?
    /// Claude Code resumed it, so `startedAt` is that moment, and `cost` holds what it spent before.
    public var resumed: Bool?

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
        case id, kind, parent, name, description, type, model, effort, context, status, doing, startedAt, endedAt, failure, text, lines, cost, resumed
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
            text: try c.countIfPresent(.text), lines: try c.decodeIfPresent([Line].self, forKey: .lines), cost: c.dollarsIfSaid(.cost),
            resumed: (try? c.decodeIfPresent(Bool.self, forKey: .resumed)) ?? nil)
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
