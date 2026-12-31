import Foundation

/// A layout that is handed over beside a first one, as it was changed. A line without a size that is as it was takes the size that the
/// first says, so nobody writes it twice. Messages are such a line too: no size is asked of them, and one that the first says holds. Fewer agents that each do more are another line, and their size is asked for.
struct StandingLines: Sendable {
    /// The layout with the sizes it took.
    let takeoff: Takeoff
    /// Those that took one.
    let ids: [LineID]

    init(_ changed: Takeoff, beside first: Takeoff, in session: CallingSession?) {
        var takeoff = changed, ids: [LineID] = []
        for (place, line) in changed.lines.enumerated() where line.size == nil {
            guard let before = first[line.id], let size = before.agents?.size ?? before.own?.size, line.isAsBefore(before, in: session) else { continue }
            takeoff.lines[place] = line.of(size)
            ids.append(line.id)
        }
        (self.takeoff, self.ids) = (takeoff, ids)
    }
}

extension Takeoff.Line {
    /// What the ladder is asked for the usual agent that the line's size is said against. Nil for an added line, and for one that takes its model
    /// or its effort from a session that is not known.
    func asked(in session: CallingSession?) -> Ladder.Asked? {
        switch work {
        case .agents(let agents):
            guard let family = agents.model ?? session?.family, let effort = agents.effort ?? session?.effort else { return nil }
            return agents.asked(family, effort)
        case .session: return session.map { Ladder.Asked(family: $0.family, effort: $0.effort, type: nil, of: .launch) }
        case .added: return nil
        }
    }

    /// Whether work that a size is asked of says one. Nil for a message and an added line, of which none is.
    var saysSize: Bool? {
        switch work {
        case .agents(let agents): agents.again == nil ? agents.size != nil : nil
        case .session(let own): own.size != nil
        case .added: nil
        }
    }

    /// The same line with this size.
    func of(_ size: Takeoff.Size) -> Takeoff.Line {
        func with(_ work: Takeoff.Work) -> Takeoff.Line { Takeoff.Line(id: id, does: does, quote: quote, work: work) }
        switch work {
        case .agents(var agents):
            agents.size = size
            return with(.agents(agents))
        case .session(var own):
            own.size = size
            return with(.session(own))
        case .added: return self
        }
    }

    func isSameCount(as other: Takeoff.Line) -> Bool {
        agents.map { [$0.count.lowest, $0.count.highest] } == other.agents.map { [$0.count.lowest, $0.count.highest] }
    }

    /// Whether one usual agent stands behind both and is handed and reads the same, or the session does the same. A model named and the session's own
    /// are one when they are the same.
    func isGivenAs(_ other: Takeoff.Line, in session: CallingSession?) -> Bool {
        switch (work, other.work) {
        case (.agents(let a), .agents(let b)):
            (a.model == b.model && a.effort == b.effort && a.type == b.type && a.minutes == b.minutes || asked(in: session).map { $0 == other.asked(in: session) } ?? false)
                && a.kind == b.kind && a.again == b.again && a.carries == b.carries && a.reads == b.reads
        case (.session(let a), .session(let b)): a.brief == b.brief && a.reads == b.reads
        case (.added, .added): true
        default: false
        }
    }

    /// Whether nothing but the size can tell the two apart.
    func isAsBefore(_ first: Takeoff.Line, in session: CallingSession?) -> Bool {
        does == first.does && isSameCount(as: first) && isGivenAs(first, in: session) && agents?.briefs == first.agents?.briefs
    }
}
