import Foundation

/// What each line of a layout without sizes is measured against, as whoever writes the sizes reads it, cold: the usual agent, how far past ones
/// of the same kind fell from it, and the latest of them one by one, all by the measure that a size is written in.
///
/// It says no percent of a limit and no amount of work, and not what the engine allows for a size: the reader would allow for it twice.
public enum YardstickText {
    private typealias Numbers = EstimateNumbers

    public static func text(_ yardsticks: Yardsticks) -> String {
        if yardsticks.isMixed {
            return "No size on \(called(yardsticks.lacking.map(\.line))), and there is one on the others. Every line has a size, but for an again line, or none has."
        }
        var said = [head(yardsticks)]
        if !yardsticks.unnamed.isEmpty { said.append("Files under source that no line names: \(EstimateText.some(yardsticks.unnamed.map { Takeoff.printed($0) })).") }
        // What agents of a type launch is said once, however many yardsticks name the type.
        var types: Set<String> = []
        said += yardsticks.all.map { one in Self.said(one, yardsticks.session, isTypeNew: one.asked.type.map { types.insert($0).inserted } ?? false) }
        if !yardsticks.unknown.isEmpty {
            let isOne = yardsticks.unknown.count == 1
            said.append("\(called(yardsticks.unknown)) \(isOne ? "takes its model or its" : "take their model or their") effort from this session, and which session asks is not known, so nothing can be shown."
                + " A size is still written.")
        }
        return said.joined(separator: "\n\n")
    }

    private static func called(_ lines: [LineID]) -> String { FitText.list(lines.map { "\"\($0.said)\"" }) }

    // MARK: - The head

    private static func head(_ yardsticks: Yardsticks) -> String {
        let lines = yardsticks.takeoff.lines, isOne = yardsticks.lacking.count == 1, read = "The layout is read: \(Numbers.many(lines.count, "line"))"
        let how = "from this person's own record. A size says what one takes against the usual one, and past agents are said the same way."
        guard yardsticks.isBesideFirst else {
            let again = lines.filter { $0.agents?.again != nil }.map(\.id)
            return read + ", and no size on \(lines.count == 1 ? "it" : "any"). Here is what \(isOne ? "it" : "each") is measured against, \(how)"
                + " When the whole layout is handed over again with one on \(lines.count == 1 ? "it" : "every line")\(again.isEmpty ? "" : " but \(called(again))"), the answer is the estimate."
        }
        let sizes = yardsticks.standing.map { Numbers.tenths(yardsticks.takeoff[$0]!.size!) }
        let stands = switch yardsticks.standing.count {
        case 0: ""
        case 1: " \(called(yardsticks.standing)) stands as it did, where the first says a size of \(sizes[0])."
        default: " \(called(yardsticks.standing)) stand as they did, where the first says sizes of \(FitText.list(sizes))."
        }
        let why = [(Yardsticks.Why.isNew, "is new", "are new"), (.hasChanged, "has changed", "have changed"), (.hadNone, "has none in the first either", "have none in the first either")]
            .compactMap { why, one, several -> String? in
                let these = yardsticks.lacking.filter { $0.why == why }.map(\.line)
                return these.isEmpty ? nil : "\(called(these)) \(these.count == 1 ? one : several)"
            }
        return read + ".\(stands) \(FitText.list(why)), and \(isOne ? "it has" : "they have") no size yet. Here is what \(isOne ? "it is" : "they are") measured against, \(how)"
            + " When the whole layout is handed over again beside the first, with one on \(isOne ? "it" : "them") too, the answer sets the two beside each other."
    }

    // MARK: - One yardstick

    private static func said(_ one: Yardsticks.Yardstick, _ session: CallingSession?, isTypeNew: Bool) -> String {
        let asked = one.asked, noun = asked.of == .pane ? "pane" : "agent", effort = asked.effort.rawValue
        let against = "\(called(one.lines)), against your usual \(asked.family.name) \(noun) at \(effort)"
        let part = one.own.isEmpty ? "" : ", with the whole of this session's part in \(called(one.own)) against one of them"
        guard let known = one.known else {
            let few = Estimate.Missing.tooFew(asked.family, of: asked.of == .pane ? .panes : .agents, shortest: 0).said
            return "\(against)\(part). \(few.prefix(1).uppercased() + few.dropFirst()), so nothing can be shown. A size is still written."
        }
        let type = asked.type.map { Takeoff.printed($0, most: 40) }, stands = UsualAgentWords(known.usual, asked.family, asked.effort, type: asked.type, minutes: nil, noun: noun, oneStretch: nil)
        var first = against
        if known.shown.alike == .type { first += " of type \(type!)" }
        first += part + "."
        if !stands.isMean {
            first += " " + stands.words
        } else if known.shown.alike != .type, let type, let few = known.usual.stands.ofType?.count {
            first += few == 0 ? " None of type \(type) is on record at \(effort)." : " It leans to the \(few) of type \(type) that \(few == 1 ? "is" : "are") on record at \(effort)."
        }
        if !one.own.isEmpty, let session {
            first += known.requests.map { " " + $0.said(like: session).words + "." } ?? " Fewer than five agents have their requests on record, so a session's own part has no figure yet."
        }
        var lines = [first + " " + spread(known, asked)]
        if let stretch = known.oneStretch { lines.append("\(stretch.said(of: "those \(stretch.of)")).") }
        if isTypeNew, let type, let own = known.ownAgents { lines.append(launched(own, type)) }
        return (lines + past(known, asked)).joined(separator: "\n  ")
    }

    /// In tenths of the usual one, "under 0.1" where it prints as nothing.
    private static func tenths(_ times: Double) -> String { times < 0.05 ? "under 0.1" : Numbers.factor(times) }

    /// "The latest 50 of that type: a tenth took under 0.2 of it, a quarter under 0.5, half under 0.8, a quarter over 1.1, a tenth over 1.9."
    private static func spread(_ known: Yardsticks.Known, _ asked: Ladder.Asked) -> String {
        let times = known.shown.agents.map { max($0.units / known.usual.units, 1e-6) }, powers = times.map { log2($0) }.sorted(), count = times.count
        let which = switch known.shown.alike {
        case .type: " of that type"
        case .effort: ""
        case .model: " at every effort"
        }
        let (least, most) = (tenths(times.min()!), tenths(times.max()!))
        if least == most { return "The latest \(count)\(which) each took about \(most) of it." }
        /// A share below a number that prints as nothing is still below a tenth.
        func under(_ share: Double) -> String { "under \(max(powers.times(at: share), 0.1) == 0.1 ? "0.1" : Numbers.factor(powers.times(at: share)))" }
        func over(_ share: Double) -> String { "over \(Numbers.factor(powers.times(at: share)))" }
        // Of fewer than ten nobody is a tenth.
        guard count >= UsualAgent.enough else { return "The latest \(count)\(which) took from \(least) to \(most) of it, and half \(under(0.5))." }
        return "The latest \(count)\(which): a tenth took \(under(0.1)) of it, a quarter \(under(0.25)), half \(under(0.5)), a quarter \(over(0.75)), a tenth \(over(0.9))."
    }

    /// Which types launch others is on record, so nobody has to open the file of one to know it.
    private static func launched(_ own: OwnAgents, _ type: String) -> String {
        guard own.launching > 0 else { return "None of the latest \(own.agents) of type \(type) launched any." }
        return "\(own.launching) of the latest \(own.agents) of type \(type) launched agents of \(own.launching == 1 ? "its" : "their") own, which took \(Numbers.times(own.times, what: "what those \(own.agents) took"))."
            + " A size is of the agent's own turns, so what it launches is a line of its own, with \"to\"."
    }

    /// The most past agents that are listed.
    private static let most = 12

    /// The latest twelve, one by one, with the largest of all that are shown in the place of the twelfth when it is not among them.
    private static func past(_ known: Yardsticks.Known, _ asked: Ladder.Asked) -> [String] {
        let agents = known.shown.agents, units = agents.map(\.units).max()!, largest = agents.lastIndex { $0.units == units }!
        var listed = Array(agents.indices.suffix(most).reversed())
        let isLargestLast = !listed.contains(largest)
        if isLargestLast { listed[most - 1] = largest }
        let which = switch known.shown.alike {
        case .type: "of that type at \(asked.effort.rawValue)"
        case .effort: "at \(asked.effort.rawValue)"
        case .model: "at every effort"
        }
        return ["Past ones \(which), the latest first\(isLargestLast ? ", and the largest of the \(agents.count) last" : ""):"] + listed.map { place in
            let agent = agents[place], minutes = Whole.points(agent.minutes)
            let type = known.shown.alike == .type ? nil : agent.type.map { "of type \(Takeoff.printed($0, most: 40)), " }
            let effort = known.shown.alike == .model ? agent.effort.map { " at \($0.rawValue)" } : nil
            return "- \(type ?? "")took \(tenths(agent.units / known.usual.units))\(effort ?? "") in " + (agent.shape.map { Numbers.many(Int($0.requests), "request") + " and " } ?? "")
                + (minutes == 0 ? "under a minute" : Numbers.many(minutes, "minute")) + (agent.shape?.briefChars.map { ", on a brief of \(Numbers.whole($0)) characters" } ?? "")
        }
    }
}
