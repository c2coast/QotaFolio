import Foundation

/// What the work of an estimate took, as a value: for each line how many ran and how much each took, what the loop launched and no line
/// has, and what the loop did itself. All of it is numbers and Claude Code's own words for a model, an effort, a kind and a type of agent.
///
/// Every account that is printed is printed from this and from the estimate it is of, fresh or a year old, so it needs the runs no more: they are
/// kept for thirty days, and this for good. `EstimateJSON.swift` says how it is written.
///
/// Beside what an account prints it holds what a later learner needs and nothing learns from yet: what each agent of a line came to, in the
/// order they ended, and what the session did itself.
public struct EstimateAccount: Sendable, Equatable {
    public typealias Work = [FanOut.Family: Double]

    /// When the last of the work ended, or as far as what still ran was heard. Nil when the loop launched no agent for the estimate, and then there is
    /// no work to hold it against.
    public internal(set) var endedAt: Date?
    /// One for each line of the estimate, in its order.
    public internal(set) var lines: [Line]
    /// The groups of lines whose agents nothing tells apart, by their places. Which agent was of which is then known from the order they began alone.
    public internal(set) var alike: [[Int]] = []
    /// What the loop launched, or asked an agent of the work, and no line has. What agents launched themselves and no line has. What the loop asked agents
    /// from before the estimate.
    public internal(set) var inNoPart = Beside(), nested = Beside(), older = Beside()
    /// What the loop launched after a pause and is taken as other work.
    public internal(set) var other: Other?
    /// How many agents still ran.
    public internal(set) var running = 0
    /// What the loop did itself from the estimate to the end of the turn in which the work ended. It is kept, and no text says it: what a lead does after its
    /// last agent is in it, and nothing says whether that is of the work.
    public internal(set) var session: Session?
    /// What the next estimates learn from. Nil until the loop said that the work was over and none of its agents runs.
    public internal(set) var held: Held?

    public struct Line: Sendable, Equatable {
        /// The line's place in the estimate.
        public let place: Int
        /// How many of a line's agents began, without those that were stopped and did not go on.
        public internal(set) var ran = 0
        /// Empty when none of it ran. Nil for work that the session did itself, which nothing tells apart, and for its own turns when they are not known.
        public internal(set) var took: Work?
        /// The units of each agent that ended with an answer and was heard whole, in the order they ended.
        public internal(set) var each: [Double] = []
        /// How many were stopped or failed, how many said no end, and how many were heard only in part.
        public internal(set) var stopped = 0, unheard = 0, inPart = 0
        /// How many messages the line got.
        public internal(set) var messages = 0
        /// The requests that the session made while agents ran, for its own turns.
        public internal(set) var requests: Int?
    }

    /// Work that no line has.
    public struct Beside: Sendable, Equatable {
        public internal(set) var took: Work = [:]
        public internal(set) var messages = 0
        public internal(set) var who: [Who] = []

        var isEmpty: Bool { messages == 0 && who.isEmpty }
    }

    public struct Other: Sendable, Equatable {
        /// When the first of them began.
        public let from: Date
        public internal(set) var who: [Who]
    }

    /// So many agents alike.
    public struct Who: Sendable, Equatable {
        public let family: FanOut.Family, effort: FanOut.Effort?
        public internal(set) var type: String?
        public let kind: Takeoff.Kind
        public internal(set) var agents: Int
    }

    public struct Session: Sendable, Equatable {
        public let requests: Int
        /// Nil when one of its turns is on a model with no price.
        public let took: Work?
    }

    /// In the engine's unit of work, over every model.
    public struct Held: Sendable, Equatable { public let said: Double, took: Double }
}

// MARK: - From the runs

extension EstimateAccount {
    init(_ work: EstimateWork, among pieces: WorkPieces) {
        let kept = work.kept, turns = OwnTurns(work, pieces)
        lines = kept.lines.enumerated().map { place, line in
            switch line.who {
            case .ownWork: return Line(place: place)
            case .ownTurns: return Line(place: place, took: turns?.work, requests: turns?.requests)
            case .agents, .askedLater:
                let ofLine = work.ofLine[place]
                return Line(place: place, ran: work.ran(place), took: EstimateWork.took(ofLine),
                            each: ofLine.filter(\.teaches).sorted { ($0.endedAt, $0.turns[0].turn) < ($1.endedAt, $1.turns[0].turn) }.map(\.units),
                            stopped: ofLine.count { $0.state == .stopped }, unheard: ofLine.count { $0.state == .unheard }, inPart: ofLine.count { !$0.isHeardWhole },
                            messages: ofLine.count(where: \.isMessage))
            }
        }
        (alike, inNoPart, nested, older) = (work.alike, Beside(work.inNoPart), Beside(work.nested), Beside(work.older))
        other = work.other.first.map { Other(from: $0.startedAt, who: Who.of(work.other)) }
        running = Set(work.all.filter { $0.state == .runs }.map(\.agent)).count
        guard work.hasLaunched else { return }
        let end = work.quietSince ?? work.all.map(\.endedAt).max()!
        endedAt = end
        session = Session(work, pieces, until: end)
        if work.overAt != nil { hold(against: kept) }
    }

    /// An estimate that nothing was launched for.
    init(ofNothingFor kept: KeptEstimate) {
        lines = kept.lines.enumerated().map { place, line in
            switch line.who {
            case .ownWork, .ownTurns: Line(place: place)
            case .agents, .askedLater: Line(place: place, took: [:])
            }
        }
    }

    /// What the runs until `now` say of an estimate.
    ///
    /// - `loop`: the one that asked for it.
    /// - `runs` and `rows`: from thirty days before it was made.
    /// - `overAt`: when the loop said that the work was over. Nil when it did not.
    public init(of kept: KeptEstimate, by loop: String, runs: [Run], rows: [AgentRun], overAt: Date?, at now: Date) {
        let pieces = WorkPieces(runs, rows, at: now)
        self.init(EstimateWork(kept, by: loop, among: pieces, overAt: overAt), among: pieces)
    }

    /// Once the loop has said that the work is over: what the next estimates learn from. While an agent of it runs this is a part of its work.
    mutating func hold(against kept: KeptEstimate) {
        guard endedAt != nil, running == 0 else { return }
        let estimate = HeldEstimate(kept: kept, account: self), parts = kept.lines.indices.compactMap { try? estimate.part($0).get() }
        func units(_ work: Work) -> Double { work.values.reduce(0, +) }
        held = Held(said: parts.reduce(0) { $0 + units($1.said) }, took: parts.reduce(units(inNoPart.took)) { $0 + units($1.took) })
    }

    /// The same with no type of agent in it. Agents that differed by their type alone are then one entry.
    func withoutTypes() -> EstimateAccount {
        var account = self
        account.inNoPart.who = Who.withoutTypes(inNoPart.who)
        account.nested.who = Who.withoutTypes(nested.who)
        account.other?.who = Who.withoutTypes(other?.who ?? [])
        return account
    }
}

extension EstimateAccount.Beside {
    init(_ pieces: [WorkPiece]) {
        self.init(took: EstimateWork.took(pieces), messages: pieces.count(where: \.isMessage), who: EstimateAccount.Who.of(pieces.filter { !$0.isMessage }))
    }
}

extension EstimateAccount.Who {
    /// One for each model, effort, type and kind, in the order the first of each began.
    static func of(_ pieces: [WorkPiece]) -> [Self] { merged(pieces.map { Self(family: $0.family, effort: $0.effort, type: $0.type, kind: $0.kind, agents: 1) }) }

    static func withoutTypes(_ who: [Self]) -> [Self] { merged(who.map { Self(family: $0.family, effort: $0.effort, type: nil, kind: $0.kind, agents: $0.agents) }) }

    private static func merged(_ who: [Self]) -> [Self] {
        var all: [Self] = []
        for one in who {
            if let at = all.firstIndex(where: { ($0.family, $0.effort, $0.type, $0.kind) == (one.family, one.effort, one.type, one.kind) }) { all[at].agents += one.agents } else { all.append(one) }
        }
        return all
    }
}

private extension EstimateAccount.Session {
    /// The loop's turns from the estimate on that began before the work ended or within a minute of it, less what the turn that asked had made by then. Nil
    /// when no turn of the loop is on record.
    init?(_ work: EstimateWork, _ pieces: WorkPieces, until end: Date) {
        let turns = pieces.runs.filter { $0.agent == work.loop && $0.endedAt >= work.kept.at && $0.startedAt <= end.addingTimeInterval(60) }
        guard !turns.isEmpty else { return nil }
        let asked = turns.contains { $0.startedAt < work.kept.at } ? work.kept.asked : nil
        requests = max(0, turns.reduce(0) { $0 + $1.requests } - (asked?.requests ?? 0))
        let units = pieces.units(of: turns)
        // The turn that asked is among them, so a model that it had used is there.
        took = units?.reduce(into: [:]) { $0[$1.key] = max(0, $1.value - (asked?.units?[$1.key] ?? 0)) }
    }
}

/// What of an estimate can be held against what its work took. The next estimates learn from it in units, and the account that a person reads
/// judges it in percent of a week, so the two come to one judgement of one work.
///
/// A part that never ran stays in what was said, and what the loop launched past the parts is in what it took: both are the layout's own miss.
struct HeldEstimate {
    let kept: KeptEstimate, account: EstimateAccount

    /// Why a part is on neither side.
    enum Out: Error, CaseIterable { case noFigure, notApart, notKnown }

    /// What was said of a part and what it took, nothing when none of it ran.
    func part(_ place: Int) -> Result<(said: EstimateAccount.Work, took: EstimateAccount.Work), Out> {
        let line = kept.lines[place]
        if line.who == .ownWork { return .failure(.notApart) }
        guard let took = account.lines[place].took else { return .failure(.notKnown) }
        return line.likely.map { .success(($0, took)) } ?? .failure(.noFigure)
    }
}
