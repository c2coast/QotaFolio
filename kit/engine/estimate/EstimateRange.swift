import Foundation

/// What an estimate says of its range and of what it learned from the past: how wide the range is and what makes it so, the level of
/// its agents, and whose judgement the sizes are.
///
/// What a layout leaves out or guesses is named first, because that is what whoever lays out the work can still say. A width that
/// nothing of the person's own stands behind is said to be a fixed start.
struct EstimateRange {
    private let learned: Learned
    /// Whether agents that have not run yet are in the figure at the level.
    private var hasAgents: Bool
    private var hasOwnWork: Bool, hasPanes: Bool, hasSizes: Bool, isOpen: Bool
    /// Whether the work runs, so that the range lies on what of it has not ended.
    private let isUnderWay: Bool

    init(_ estimate: Estimate) {
        learned = estimate.learned
        let lines = zip(estimate.takeoff.lines, estimate.lines), agents = estimate.takeoff.lines.compactMap(\.agents)
        hasAgents = lines.contains { line, sized in
            guard case .agents = sized.basis else { return false }
            return line.agents!.isLikePastBodies
        }
        hasOwnWork = estimate.takeoff.lines.contains { $0.own != nil }
        hasPanes = agents.contains { $0.kind == .pane }
        hasSizes = estimate.takeoff.lines.contains { $0.size != nil }
        isOpen = agents.contains { $0.count.lowest < $0.count.highest }
        isUnderWay = false
    }

    /// What a reading of an estimate says while its work runs. How the likely figure was levelled was said when the estimate was made.
    init(_ reading: EstimateReading) {
        (learned, isUnderWay, hasAgents) = (reading.learned, true, false)
        let open = reading.lines.filter { !$0.hasEnded }.map { (reading.work.kept.lines[$0.place], $0) }
        hasOwnWork = open.contains { $0.0.who == .ownWork }
        hasPanes = open.contains { $0.0.agents?.kind == .pane }
        hasSizes = open.contains { $0.0.size != nil }
        isOpen = open.contains { $0.1.toCome.lowerBound < $0.1.toCome.upperBound }
    }

    /// The same once for two layouts: they are priced from one record, which gives both one level and one range.
    func beside(_ changed: EstimateRange) -> EstimateRange {
        var both = self
        both.hasAgents = hasAgents || changed.hasAgents
        both.hasOwnWork = hasOwnWork || changed.hasOwnWork
        both.hasPanes = hasPanes || changed.hasPanes
        both.hasSizes = hasSizes || changed.hasSizes
        both.isOpen = isOpen || changed.isOpen
        return both
    }

    /// Lines of the answer: the range, then the level, then the sizes.
    var said: [String] { [([width, layouts, agents] + [untested].compactMap(\.self)).joined(separator: " "), level, sizes].compactMap(\.self) }

    private var width: String {
        let ends = learned.ofLayout.ends, low = ends.lowerBound < 0.05 ? "under 0.1" : EstimateNumbers.tenths(ends.lowerBound)
        let times = "from \(low) to \(EstimateNumbers.factor(ends.upperBound)) times"
        return (isUnderWay ? "The range of what has not ended is \(times) its likely figure" : "The range is \(times) the likely figure") + ", which is meant as its middle."
            + (isOpen ? " The range is wider where a number is not known yet." : "")
    }

    /// The layout's own miss, and what estimates that ended say of it.
    private var layouts: String {
        let ended = learned.estimates, start = "Much of that width is what a layout leaves out or guesses: agents that no part has, a number not known, a part that never runs. "
        guard !ended.isEmpty else { return start + "That is a fixed start, because none of your estimates can be held against its work yet." }
        let above = ended.count(where: \.isAbove), below = ended.count(where: \.isBelow), under = ended.count(where: \.isUnder)
        func many(_ count: Int) -> String { count == 0 ? "none" : "\(count)" }
        let came = ended.count == 1
            ? "Your one estimate whose work was said to be over ended \(above == 1 ? "above" : below == 1 ? "below" : "inside") its range, and \(under == 1 ? "under" : "not under") the likely figure. It says"
            : "Of your \(ended.count == PastMisses.most ? "latest " : "")\(ended.count) estimates whose work was said to be over, \(many(ended.count - above - below)) ended inside their range, \(many(above)) above it and \(many(below)) below,"
                + " and \(many(under)) under the likely figure. They say"
        return start + came + " nothing of what a session does itself, so the range is no narrower than a fixed start."
    }

    /// How far usual agents miss, and what says so.
    private var agents: String {
        let rest = "The rest of the width is how far \(learned.bodies == 0 ? "" : "your ")usual agents miss,", aBody = " A body of work is what one session launched until ten quiet minutes."
        switch learned.bodies {
        case 0: return "\(rest) taken as half to twice, because no past body of work of yours of three agents or more can be held against earlier work yet."
        case 1: return "\(rest) which leans on one of your past bodies of work of three agents or more and, while there are few, on half to twice." + aBody
        case ..<Learned.many: return "\(rest) which leans on \(learned.bodies) of your past bodies of work of three agents or more and, while they are few, on half to twice." + aBody
        default: return "\(rest) learned from your latest \(learned.bodies) bodies of work of three agents or more, each said again from only what was on record before it." + aBody
        }
    }

    /// Said whenever it shows: else a part would print two prices that differ, with no reason given. The middle of a few bodies and the ten
    /// made-up ones is no middle of the person's own, and is not called one.
    private var level: String? {
        let level = EstimateNumbers.hundredths(learned.level), agents = "each agent here that \(hasPanes ? "is no pane and " : "")has not run yet is counted at"
        guard hasAgents, learned.bodies > 0, level != "1.00" else { return nil }
        return learned.bodies < Learned.many ? "By the same past \(learned.bodies == 1 ? "body" : "bodies") of work \(agents) \(level) of your usual one."
            : "Your past bodies of work of three agents or more came to \(level) of their usual agents, at the middle, so \(agents) that."
    }

    private var sizes: String? {
        hasSizes ? "How large an agent is, is the layout's own judgement. Such judgements ran high where they were tested, and the figure allows for that." : nil
    }

    private var untested: String? {
        let work = [hasPanes ? "work in panes" : nil, hasOwnWork ? "work that a session does itself" : nil].compactMap(\.self)
        return work.isEmpty ? nil : "For \(FitText.list(work)), a range like this is not tested."
    }
}
