import Foundation

/// What each line of a layout without sizes is measured against, as whoever writes the sizes reads it, cold: the usual agent, how far past ones
/// of the same kind fell from it, and the latest of them one by one, all by the measure that a size is written in.
///
/// It says no percent of a limit and no amount of work, and not what the engine allows for a size: the reader would allow for it twice.
public enum YardstickText {
    private typealias Numbers = EstimateNumbers

    public static func text(_ yardsticks: Yardsticks) -> String {
        if yardsticks.isMixed {
            // No size is asked of messages, so they may have none and the others one.
            let lacking = yardsticks.lacking.map(\.line), unasked = yardsticks.takeoff.lines.filter { $0.size == nil && !lacking.contains($0.id) }.map(\.id)
            return "No size on \(called(lacking)), and there is one on the others\(unasked.isEmpty ? "" : " but \(called(unasked))"). Every line has a size, but for an again line, or none has."
        }
        var said = [head(yardsticks)]
        if !yardsticks.unnamed.isEmpty { said.append("Files under source that no line names: \(EstimateText.some(yardsticks.unnamed.map { Takeoff.printed($0) })).") }
        // What agents of a type launch is said once, by the first yardstick of the type that has it.
        var types: Set<String> = []
        said += yardsticks.all.map { one in Self.said(one, yardsticks.session, saysLaunched: one.ownAgents != nil && types.insert(one.asked.type!).inserted) }
        if !yardsticks.unknown.isEmpty {
            let isOne = yardsticks.unknown.count == 1
            said.append("\(called(yardsticks.unknown)) \(isOne ? "takes its model or its" : "take their model or their") effort from this session, and the model, effort or context of the session that asks is not known, so nothing can be shown."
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
            let again = lines.filter { $0.agents?.again != nil }.map(\.id), sized = lines.filter { $0.size != nil }.map(\.id)
            return read + ", and no size on \(lines.count == 1 ? "it" : "any")\(sized.isEmpty ? "" : " but \(called(sized))"). Here is what \(isOne ? "it" : "each") is measured against, \(how)"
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
        // The two are set beside each other when both say sizes throughout, so a line of the first that has none needs one there too.
        let unsized = yardsticks.unsizedInFirst.isEmpty ? "" : ", and on \(called(yardsticks.unsizedInFirst)) in the first"
        return read + ".\(stands) \(FitText.list(why)), and \(isOne ? "it has" : "they have") no size yet. Here is what \(isOne ? "it is" : "they are") measured against, \(how)"
            + " When the whole layout is handed over again beside the first, with one on \(isOne ? "it" : "them") too\(unsized), the answer sets the two beside each other."
    }

    // MARK: - One yardstick

    /// "of type reviewer", as a text prints it.
    private static func ofType(_ type: String) -> String { "of type \(Takeoff.printed(type, most: 40))" }

    private static func said(_ one: Yardsticks.Yardstick, _ session: CallingSession?, saysLaunched: Bool) -> String {
        var lines = [first(one, session)]
        if let stretch = one.known?.oneStretch { lines.append("\(stretch.said(of: "those \(stretch.of)")).") }
        if saysLaunched, let own = one.ownAgents { lines.append(launched(own, one.asked.type!, isShown: one.known != nil)) }
        return (lines + (one.known.map { past($0, one.asked) } ?? [])).joined(separator: "\n  ")
    }

    /// What the lines are measured against, what that stands on, and how far past agents fell from it.
    private static func first(_ one: Yardsticks.Yardstick, _ session: CallingSession?) -> String {
        let asked = one.asked, noun = asked.of == .pane ? "pane" : "agent", effort = asked.effort.rawValue
        let against = "\(called(one.lines)), \(one.isOwn ? "which this session does itself, against the requests of" : "against") your usual \(asked.family.name) \(noun) at \(effort)"
        guard let known = one.known else {
            let few = (one.isOwn ? Estimate.Missing.tooFewAgents : .tooFew(asked.family, of: asked.of == .pane ? .panes : .agents, shortest: 0)).said
            return "\(against). \(few.prefix(1).uppercased() + few.dropFirst()), so nothing can be shown. A size is still written."
        }
        let stands = switch known.usual {
        case .work(let usual): Self.stands(usual, asked, isOfType: known.shown.alike == .type, noun)
        case .requests(let usual): Self.stands(usual, session!)
        }
        return "\(against)\(stands) \(spread(known))"
    }

    /// The end of the first sentence, and on what the usual agent leans where it is no mean of those shown.
    private static func stands(_ usual: UsualAgent, _ asked: Ladder.Asked, isOfType: Bool, _ noun: String) -> String {
        let words = UsualAgentWords(usual, asked.family, asked.effort, type: asked.type, minutes: nil, noun: noun, oneStretch: nil), effort = asked.effort.rawValue
        let named = isOfType ? " \(ofType(asked.type!))." : "."
        if !words.isMean { return "\(named) \(words.words)" }
        guard !isOfType, let type = asked.type.map(ofType), let few = usual.stands.ofType?.count else { return named }
        return named + (few == 0 ? " None \(type) is on record at \(effort)." : " It leans to the \(few) \(type) that \(few == 1 ? "is" : "are") on record at \(effort).")
    }

    /// The same of its requests: ", about 20.", or where they are not those of the session's own model and effort what they are.
    private static func stands(_ usual: Ladder.Requests, _ session: CallingSession) -> String {
        let said = usual.said(like: session)
        return said.areLeaning || usual.isEveryModel ? ". \(said.words)." : ", about \(Whole.points(usual.count))."
    }

    /// In tenths of the usual one, "under 0.1" where it prints as nothing.
    private static func tenths(_ times: Double) -> String { times < 0.05 ? "under 0.1" : Numbers.factor(times) }

    /// "The latest 50 of that type: a tenth took under 0.2 of it, a quarter under 0.5, half under 0.8, a quarter over 1.1, a tenth over 1.9."
    private static func spread(_ known: Yardsticks.Known) -> String {
        let times = known.shown.agents.map { max(known.times($0), 1e-6) }, powers = times.map { log2($0) }.sorted(), count = times.count
        var which = switch known.shown.alike {
        case .type: " of that type"
        case .effort: known.isEveryModel ? " of every model" : ""
        case .model: known.isEveryModel ? " of every model at every effort" : " at every effort"
        }
        if !known.areLatest { which += " that have their requests on record" }
        let (took, it) = known.isRequests ? ("made", "that") : ("took", "it")
        let (least, most) = (tenths(times.min()!), tenths(times.max()!))
        if least == most { return "The latest \(count)\(which) each \(took) about \(most) of \(it)." }
        /// A share below a number that prints as nothing is still below a tenth.
        func under(_ share: Double) -> String { "under \(max(powers.times(at: share), 0.1) == 0.1 ? "0.1" : Numbers.factor(powers.times(at: share)))" }
        func over(_ share: Double) -> String { "over \(Numbers.factor(powers.times(at: share)))" }
        // Of fewer than ten nobody is a tenth.
        guard count >= UsualAgent.enough else { return "The latest \(count)\(which) \(took) from \(least) to \(most) of \(it), and half \(under(0.5))." }
        return "The latest \(count)\(which): a tenth \(took) \(under(0.1)) of \(it), a quarter \(under(0.25)), half \(under(0.5)), a quarter \(over(0.75)), a tenth \(over(0.9))."
    }

    /// Which types launch others is on record, so nobody has to open the file of one to know it.
    ///
    /// - `isShown`: whether past agents of the line's own model are shown. Where none is, these are of others.
    private static func launched(_ own: OwnAgents, _ type: String, isShown: Bool) -> String {
        let these = "of the latest \(own.agents) \(ofType(type))\(isShown ? "" : ", on any model,")"
        guard own.launching > 0 else { return "None \(these) launched any." }
        return "\(own.launching) \(these) launched agents of \(own.launching == 1 ? "its" : "their") own, which took \(Numbers.times(own.times, what: "what those \(own.agents) took"))."
            + " A size is of the agent's own turns, so what it launches is a line of its own, with \"to\"."
    }

    /// The most past agents that are listed.
    private static let most = 12

    /// The latest twelve, one by one, with the largest of all that are shown in the place of the twelfth when it is not among them.
    private static func past(_ known: Yardsticks.Known, _ asked: Ladder.Asked) -> [String] {
        let agents = known.shown.agents, times = agents.map(known.times), largest = times.lastIndex(of: times.max()!)!
        var listed = Array(agents.indices.suffix(most).reversed())
        let isLargestLast = !listed.contains(largest)
        if isLargestLast { listed[most - 1] = largest }
        let which = (known.shown.alike == .type ? "of that type " : known.isEveryModel ? "of every model " : "") + "at \(known.shown.alike == .model ? "every effort" : asked.effort.rawValue)"
        return ["Past ones \(which), the latest first\(isLargestLast ? ", and the largest of the \(agents.count) last" : ""):"]
            + listed.map { "- " + said(agents[$0], tenths(times[$0]), known) }
    }

    /// "of type auditor, took 0.9 in 92 requests and 21 minutes, on a brief of 6,569 characters", or by its requests "made 0.9 of it: 46 requests in 21 minutes".
    /// It says the type, the model and the effort where the heading does not.
    private static func said(_ agent: PastWork, _ times: String, _ known: Yardsticks.Known) -> String {
        let minutes = Whole.points(agent.minutes), long = minutes == 0 ? "under a minute" : Numbers.many(minutes, "minute")
        let type = known.shown.alike == .type ? nil : agent.type.map { ofType($0) + ", " }
        let on = (known.isEveryModel ? " on \(agent.family.name)" : "") + (known.shown.alike == .model ? agent.effort.map { " at \($0.rawValue)" } ?? "" : "")
        let requests = agent.shape.map { Numbers.many(Int($0.requests), "request") }
        return (type ?? "") + (known.isRequests ? "made \(times) of it\(on): \(requests!) in " : "took \(times)\(on) in \(requests.map { $0 + " and " } ?? "")") + long
            + (agent.shape?.briefChars.map { ", on a brief of \(Numbers.whole($0)) characters" } ?? "")
    }
}

private extension Yardsticks.Known {
    var isRequests: Bool { if case .requests = usual { true } else { false } }
    /// Whether those shown are of any model, because too few of the session's say their requests.
    var isEveryModel: Bool { if case .requests(let usual) = usual { usual.isEveryModel } else { false } }
}
