import Foundation

/// The answer to a layout without sizes: what each line is measured against, for whoever then writes them. A size says what one agent takes
/// against the usual one of the line, and a reader who is shown past agents by that same measure judges better than one who is not. The size of
/// what the session does itself multiplies the requests of a usual agent and not what it takes, so its measure is requests.
///
/// A layout with no size is priced as well when it is asked to be. Which of the two answers a caller gets is the caller's to say.
/// `YardstickText` says this one, and it has no percent in it.
public struct Yardsticks: Sendable {
    let takeoff: Takeoff
    /// Whether some lines say a size and others none, with no first layout to take one from. Nothing is measured then.
    let isMixed: Bool
    /// The lines that took their size from the first layout, and those that still have none. They are told apart only beside a first.
    let standing: [LineID], lacking: [(line: LineID, why: Why)]
    let isBesideFirst: Bool
    /// The lines of the first that a size is asked of and that say none.
    let unsizedInFirst: [LineID]
    let all: [Yardstick]
    /// The lines that take their model or effort from a session that is not known.
    let unknown: [LineID]
    /// The files under the layout's sources that no line names.
    let unnamed: [String]
    let session: CallingSession?

    /// Why a line of a changed layout has no size yet.
    enum Why: Sendable { case isNew, hasChanged, hadNone }

    /// What some lines are measured against: one usual agent, and the past ones that it is shown by.
    struct Yardstick: Sendable {
        let asked: Ladder.Asked
        /// Whether the session does these lines itself.
        let isOwn: Bool
        /// In the layout's order.
        var lines: [LineID]
        /// Nil when too few are on record.
        let known: Known?
        /// What past agents of the type launched, on any model. Nil for lines with no type, and for a type with fewer than ten on record.
        let ownAgents: OwnAgents?
    }

    struct Known: Sendable {
        let usual: Usual
        let shown: Ladder.Shown
        /// Whether those shown are the latest there are. Some of the latest may not say their requests, and are not shown by them.
        let areLatest: Bool
        /// The stretch of work that much of those shown came from.
        let oneStretch: Ladder.OneStretch?

        /// How many times the usual one a past agent came to.
        func times(_ agent: PastWork) -> Double {
            switch usual {
            case .work(let one): agent.units / one.units
            case .requests(let one): agent.shape!.requests / one.count
            }
        }
    }

    /// What a size multiplies: what a usual agent takes, or for the session's own work the requests that one makes.
    enum Usual: Sendable { case work(UsualAgent), requests(Ladder.Requests) }

    /// Nil when every line that takes a size says one, or has it from the first: then the layout is to be priced.
    ///
    /// - `first`: the layout that this one is a change of. One with no size gives none, and counts as not there.
    /// - `files`: what the caller measured at `takeoff.paths`.
    /// - `runs` and `record`: of the thirty days before `now`.
    public init?(of takeoff: Takeoff, beside first: Takeoff?, files: NamedFiles, session: CallingSession?, runs: [Run], record: WorkRecord, at now: Date) {
        let first = first.flatMap { $0.lines.contains { $0.saysSize == true } ? $0 : nil }
        let changed = first.map { StandingLines(takeoff, beside: $0, in: session) }, takeoff = changed?.takeoff ?? takeoff
        let lacking = takeoff.lines.filter { $0.saysSize == false }
        guard !lacking.isEmpty else { return nil }

        (self.takeoff, self.session, standing, isBesideFirst) = (takeoff, session, changed?.ids ?? [], first != nil)
        self.lacking = lacking.map { line in
            (line.id, first?[line.id].map { line.isAsBefore($0, in: session) ? .hadNone : .hasChanged } ?? .isNew)
        }
        unsizedInFirst = first?.lines.filter { $0.saysSize == false }.map(\.id) ?? []
        isMixed = first == nil && takeoff.lines.contains { $0.saysSize == true }
        unnamed = files.files(under: takeoff.source, besides: takeoff.lines.flatMap(\.paths))
        unknown = lacking.filter { $0.asked(in: session) == nil }.map(\.id)

        var all: [Yardstick] = []
        if !isMixed {
            let estimator = Estimator(files, session, runs, record, [], at: now)
            for line in lacking {
                guard let asked = line.asked(in: session) else { continue }
                let isOwn = line.own != nil, at = all.firstIndex { $0.asked == asked && $0.isOwn == isOwn } ?? all.endIndex
                if at == all.endIndex {
                    all.append(Yardstick(asked: asked, isOwn: isOwn, lines: [], known: isOwn ? session.flatMap { Self.known($0, estimator.ladder) } : Self.known(asked, estimator.ladder),
                                         ownAgents: asked.type.flatMap { OwnAgents(of: $0, arePanes: asked.of == .pane, estimator.past, runs, estimator.prices) }))
                }
                all[at].lines.append(line.id)
            }
        }
        self.all = all
    }

    private static func known(_ asked: Ladder.Asked, _ ladder: Ladder) -> Known? {
        guard let usual = ladder.usual(asked), usual.units > 0, let shown = ladder.shown(asked) else { return nil }
        return Known(usual: .work(usual), shown: shown, areLatest: true, oneStretch: asked.of == .launch ? ladder.oneStretch(among: shown.agents) : nil)
    }

    /// For what such a session does itself.
    private static func known(_ session: CallingSession, _ ladder: Ladder) -> Known? {
        guard let usual = ladder.requests(like: session), usual.count > 0, let (shown, areLatest) = ladder.shownByRequests(like: session) else { return nil }
        return Known(usual: .requests(usual), shown: shown, areLatest: areLatest, oneStretch: ladder.oneStretch(among: shown.agents))
    }
}
