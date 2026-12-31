import Foundation

/// What an estimate says of the past bodies of work that it learned its level and its range from.
///
/// A width that nothing on record stands behind is said to be fixed. One that leans on a few past bodies is said to lean, with
/// how many. From `Learned.many` on it is said to be learned, with how often a range made that way held, and only then is the
/// level said as the person's own, because the middle of a few and the ten made-up ones is mostly theirs.
struct EstimateBodies {
    private let learned: Learned, held: Int
    /// Whether agents that have not run yet, and work of the session's own, are in the figure at the level.
    private var hasAgents: Bool, hasOwnWork: Bool
    /// Whether the layout has work of the session's own at all, also with no figure.
    private var namesOwnWork: Bool
    private var hasPanes: Bool, hasSizes: Bool, isOpen: Bool
    /// Whether the work runs, so that the range lies on what of it has not ended.
    private let isUnderWay: Bool

    init(_ estimate: Estimate) {
        (learned, held) = (estimate.learned, estimate.held)
        let lines = zip(estimate.takeoff.lines, estimate.lines), agents = estimate.takeoff.lines.compactMap(\.agents)
        hasAgents = lines.contains { line, sized in
            guard case .agents = sized.basis else { return false }
            return line.agents!.isLikePastBodies
        }
        hasOwnWork = estimate.lines.contains { if case .session = $0.basis { true } else { false } }
        namesOwnWork = estimate.takeoff.lines.contains { $0.own != nil }
        hasPanes = agents.contains { $0.kind == .pane }
        hasSizes = agents.contains { $0.size != nil } || estimate.takeoff.lines.contains { $0.own?.size != nil }
        isOpen = agents.contains { $0.count.lowest < $0.count.highest }
        isUnderWay = false
    }

    /// What a reading of an estimate says while its work runs: the range that a layout of what has not ended gets today. How the
    /// likely figure was levelled was said when the estimate was made.
    init(_ reading: EstimateReading) {
        (learned, held, isUnderWay) = (reading.learned, reading.held, true)
        (hasAgents, hasOwnWork) = (false, false)
        let open = reading.lines.filter { !$0.hasEnded }.map { (reading.work.kept.lines[$0.place], $0) }
        namesOwnWork = open.contains { $0.0.who == .ownWork }
        hasPanes = open.contains { $0.0.agents?.kind == .pane }
        hasSizes = open.contains { $0.0.size != nil }
        isOpen = open.contains { $0.1.toCome.lowerBound < $0.1.toCome.upperBound }
    }

    /// Lines of the answer: the range, then the level, then the sizes.
    var said: [String] {
        [[range, untested].compactMap(\.self).joined(separator: " "), likely, level, sizes].compactMap(\.self)
    }

    /// The same lines once for two layouts priced from one record. The record gives both one level. The range can stand on bodies
    /// of two sizes, and is then said of each.
    func said(beside changed: EstimateBodies) -> [String] {
        // The one that leans on bodies of three agents or more, whose sentence can name what the level leans on too.
        var both = changed.learned.rangeStandsOn?.size == .several ? changed : self
        both.hasAgents = hasAgents || changed.hasAgents
        both.hasOwnWork = hasOwnWork || changed.hasOwnWork
        both.namesOwnWork = namesOwnWork || changed.namesOwnWork
        both.hasPanes = hasPanes || changed.hasPanes
        both.hasSizes = hasSizes || changed.hasSizes
        guard range != changed.range else { return both.said }
        // What a body is, is said at the end of the second.
        let first = changed.range.hasSuffix(Self.whatABodyIs) ? range.replacing(" " + Self.whatABodyIs, with: "") : range
        return ["In the first, " + EstimateText.opened(first), (["As changed, " + EstimateText.opened(changed.range), both.untested].compactMap(\.self)).joined(separator: " "), both.likely, both.level, both.sizes].compactMap(\.self)
    }

    private static let whatABodyIs = "A body of work is what one session launched until ten quiet minutes."

    private var range: String {
        let wider = "The range is wider where a number is not known yet.", lies = isUnderWay ? "Here it lies on what has not ended yet. " : ""
        guard let (size, bodies) = learned.rangeStandsOn else { return fixed("and not learned from your own estimates yet") }
        switch bodies {
        case 0:
            return fixed("because no past body of work of yours of \(size.said) can be held against earlier work yet")
        case ..<Learned.many:
            // The bodies of three agents or more set the level too. Those of one or two set the range alone.
            let what = size == .several && isLevelled ? "The likely figure and the range lean" : "The range leans"
            return "\(what) on \(Self.few(bodies, size)) on a fixed start of half to twice. " + lies + (isOpen ? wider + " " : "") + Self.whatABodyIs
        default:
            return "The range is learned from your latest \(bodies) bodies of work of \(size.said), each said again from only what was on record before it."
                + " A range made that way held \(held) of them. " + lies + (isOpen ? wider + " " : "") + Self.whatABodyIs
        }
    }

    /// The fixed width, around the level of the likely figure.
    private func fixed(_ why: String) -> String {
        let (low, high) = (EstimateNumbers.tenths(learned.range.lowerBound), EstimateNumbers.tenths(learned.range.upperBound))
        let ends = (low, high) == ("0.5", "2") ? "half to twice" : "\(low) to \(high) times"
        return "The range is from \(ends) the likely figure" + (isUnderWay ? " of what has not ended yet" : "") + (isOpen ? ", and wider where a number is not known yet" : "") + ". That width is fixed, \(why)."
    }

    private var isLevelled: Bool { hasAgents || hasOwnWork }

    /// The bodies that the level leans on, where the sentence on the range does not name them.
    private var likely: String? {
        guard isLevelled, learned.rangeStandsOn?.size != .several, 1..<Learned.many ~= learned.levelStandsOn else { return nil }
        return "The likely figure leans on \(Self.few(learned.levelStandsOn, .several)) on your usual agents as they are."
    }

    private static func few(_ bodies: Int, _ size: PastMisses.Size) -> String {
        "\(bodies == 1 ? "one" : "\(bodies)") of your past bodies of work of \(size.said) and, while \(bodies == 1 ? "there are" : "they are") few,"
    }

    /// Said whenever it shows: else a part would print two prices that differ, with no reason given.
    private var level: String? {
        let level = EstimateNumbers.hundredths(learned.level)
        guard isLevelled, learned.levelStandsOn >= Learned.many, level != "1.00" else { return nil }
        let agents = "each agent here that \(hasPanes ? "is no pane and " : "")has not run yet", own = "the work that this session does itself"
        return "Your past bodies of work of \(PastMisses.Size.several.said) came to \(level) of their usual agents, at the middle, so "
            + (hasAgents && hasOwnWork ? "\(agents), and \(own), is" : hasAgents ? "\(agents) is" : "\(own) is") + " counted at that."
    }

    private var sizes: String? {
        hasSizes ? "How large an agent is, is the layout's own judgement. Such judgements ran high where they were tested, and the figure allows for that." : nil
    }

    private var untested: String? {
        let work = [hasPanes ? "work in panes" : nil, namesOwnWork ? "work that a session does itself" : nil].compactMap(\.self)
        return work.isEmpty ? nil : "For \(FitText.list(work)), a range like this is not tested."
    }
}

private extension PastMisses.Size {
    var said: String {
        switch self {
        case .few: "one or two agents"
        case .several: "three agents or more"
        }
    }
}
