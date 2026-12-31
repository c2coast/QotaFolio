import Foundation

/// A body of work laid out before any of it runs, as a list of who does what: the layout. A builder's takeoff is the same
/// list, made from a drawing before a price is asked. The engine says what share of a person's limits each line is likely
/// to take, and this holds what it reads: how many agents, of which model and effort, what each is given, and what the
/// session does itself. No line holds a price or a number of tokens.
///
/// A layout is JSON, which `TakeoffReader.swift` alone reads, or a head-count in words, `6 opus high 60`, which becomes a
/// layout of one line for each group. `AddedLines.swift` puts in the lines that follow from it and that nobody writes.
public struct Takeoff: Sendable, Equatable {
    public let name: String
    /// The files and folders that the work was read from.
    public let source: [String]
    /// What the layout says it leaves out, in its own words.
    public let leftOut: [String]
    public internal(set) var lines: [Line]
    /// Whether it was made from a head-count, so nothing of the work was read.
    public let isHeadCount: Bool

    /// One line of the layout: an id, what it does in a few words, the source's own words for it, and who works.
    public struct Line: Sendable, Equatable {
        public let id: LineID
        /// None in a line made from a head-count, and in one that the program added.
        public let does: String?
        public let quote: String?
        public let work: Work
    }

    public enum Work: Sendable, Equatable {
        case agents(Agents)
        case session(OwnWork)
        /// The program put it in. Its id says which of the two it is.
        case added
    }

    /// Agents of one kind, of one model at one effort. Everything but the count is said of each one.
    public struct Agents: Sendable, Equatable {
        /// Nil for whatever the calling session runs on.
        public var model: FanOut.Family?
        public var effort: FanOut.Effort?
        /// How many there are in the whole work, also when another line's agents launch them. For an `again` line, how many
        /// messages send work back.
        public var count: Quantity
        public var type: String?
        public var kind = Kind.subagent
        public var briefs: [Brief] = []
        /// Paths that each is handed at its start, beside its brief, and paths that each will read as it works.
        public var carries: [String] = [], reads: [String] = []
        /// The characters of the report that each gives back.
        public var returns: Int?
        /// The line whose agents launch these and read their reports. Nil for the session.
        public var to: LineID?
        public var arrive: Arrival?
        public var size: Size?
        /// The line whose agents are written to again.
        public var again: LineID?
        /// The line that has to end first. Lines of one reader with the same one, or with none, go out as one launch.
        public var after: LineID?
        /// How long an agent is expected to run. Only a head-count says it, and it chooses which past agents count.
        public var minutes: Int?
    }

    /// Work that the session does in its own turns.
    public struct OwnWork: Sendable, Equatable {
        public var size: Size?
        public var brief: Brief?
        public var reads: [String] = []
    }

    /// In the words of `Run.Kind`. A workflow's agents report to their script and wake nobody. A pane's whole life is many
    /// times an agent's launch.
    public enum Kind: String, Sendable, CaseIterable { case subagent, workflow, pane }

    /// Whether the reports of a launch come back as one, or each by itself, which wakes the reader each time.
    public enum Arrival: String, Sendable, CaseIterable { case together, alone }

    public enum Brief: Sendable, Equatable { case path(String), text(String) }

    /// What one agent takes against this person's usual agent of that model and effort: 1 is usual, 0.3 a third of it. It is
    /// a judgement and no count of things, so it always has its reason.
    public struct Size: Sendable, Equatable {
        public let times: Double
        public let why: String
    }

    /// A number with where it came from: counted in the source, said by whoever plans the work, assumed by whoever laid it
    /// out, or not known yet.
    public enum Quantity: Sendable, Equatable {
        case counted(Int), stated(Int)
        case assumed(Int, why: String)
        case between(Int, Int, why: String)

        var lowest: Int {
            switch self {
            case .counted(let n), .stated(let n), .assumed(let n, _), .between(let n, _, _): n
            }
        }

        var highest: Int { if case .between(_, let high, _) = self { high } else { lowest } }

        /// Half-way between the two ends.
        var middle: Double { Double(lowest + highest) / 2 }

        /// Whether the number stands on the source or on the planner's word.
        var isKnown: Bool {
            switch self {
            case .counted, .stated: true
            case .assumed, .between: false
            }
        }
    }
}

/// What names a line: the layout's own id, or which of the two lines the program adds.
public enum LineID: Hashable, Sendable {
    case layout(String)
    /// What launching agents and reading their reports takes the session.
    case handling
    /// What agents are asked after their first report.
    case later

    /// As a text says it: on one line, and cut.
    var said: String {
        switch self {
        case .layout(let id): Takeoff.printed(id, most: 40)
        case .handling: "this session's own turns"
        case .later: "what these agents are asked after their first report"
        }
    }
}

extension Takeoff {
    /// A layout's own words as a text prints them, so that none of them can pass for a line of the answer or fill it.
    static func printed(_ words: String, most: Int = 200) -> String {
        let line = oneLine(words)
        return line.count <= most ? line : line.prefix(most - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Every path the layout names, each once: what the caller measures for `NamedFiles`.
    public var paths: [String] {
        var seen: Set<String> = []
        return (source + lines.flatMap(\.paths)).filter { seen.insert($0).inserted }
    }

    subscript(_ id: LineID) -> Line? { lines.first { $0.id == id } }
}

extension Takeoff.Line {
    var agents: Takeoff.Agents? { if case .agents(let agents) = work { agents } else { nil } }
    var own: Takeoff.OwnWork? { if case .session(let own) = work { own } else { nil } }

    /// The paths that the line names, its briefs' among them.
    var paths: [String] {
        switch work {
        case .agents(let agents): agents.briefs.compactMap(\.path) + agents.carries + agents.reads
        case .session(let own): [own.brief?.path].compactMap(\.self) + own.reads
        case .added: []
        }
    }
}

extension Takeoff.Brief {
    var path: String? { if case .path(let path) = self { path } else { nil } }
}
