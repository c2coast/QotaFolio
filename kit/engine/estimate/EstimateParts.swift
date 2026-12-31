import Foundation

/// The parts of an estimate as the text lists them, on one account's week: the largest first, and those with no figure last.
struct EstimateParts {
    private typealias Numbers = EstimateNumbers

    let on: EstimateOnAccount
    let name: String
    /// The places of the lines in the order they are listed. A part's number is its place here.
    private let order: [Int]
    private let percents: [Int: Double]

    init(_ on: EstimateOnAccount, name: String) {
        (self.on, self.name) = (on, name)
        let percents = Dictionary(uniqueKeysWithValues: on.figured.map { ($0, on.ofWeek(on.estimate.lines[$0].likely!)!) })
        self.percents = percents
        order = on.estimate.lines.indices.sorted { (percents[$1] ?? -1, $0) < (percents[$0] ?? -1, $1) }
    }

    /// "part 3", "parts 3 and 4".
    func called(_ places: [Int]) -> String {
        let numbers = places.map { order.firstIndex(of: $0)! + 1 }.sorted().map(String.init)
        return (numbers.count == 1 ? "part " : "parts ") + FitText.list(numbers)
    }

    /// " without part 3", or nothing.
    func without(_ places: [Int]) -> String { places.isEmpty ? "" : " without " + called(places) }

    var said: [String] {
        ["Where it goes, on \(name)'s week:"] + order.enumerated().flatMap { number, place in
            let (figure, detail) = said(place)
            return ["  \(number + 1). \(on.estimate.takeoff.lines[place].headline): \(figure)"] + (detail.isEmpty ? [] : ["     " + detail])
        }
    }

    private func said(_ place: Int) -> (figure: String, detail: String) {
        let line = on.estimate.takeoff.lines[place], sized = on.estimate.lines[place]
        if case .none(let why) = sized.basis {
            // The one reason that lies in the layout and not in the record.
            return (why == .noSize ? "not known: the layout does not say how large it is." : "not known. " + Self.opening(why.said) + ".", "")
        }
        guard let percent = percents[place] else {
            return ("not known. Too little \(FitText.list(on.unpriced(place).map(\.name))) work is on record on this account.", "")
        }
        let detail = switch sized.basis {
        case .agents(let basis): said(line, line.agents!, basis, one: sized.one!)
        case .session(let basis): said(basis)
        case .handling(let basis): said(basis)
        case .later(let rate): said(later: rate)
        case .none: ""
        }
        return (Numbers.percent(percent) + ".", detail)
    }

    private static func opening(_ words: String) -> String { words.prefix(1).uppercased() + words.dropFirst() }

    // MARK: - What a figure stands on

    private func one(_ units: Double, _ family: FanOut.Family) -> String { Numbers.one(on.ofWeek([family: units]) ?? 0) }

    /// What one agent of the line comes to stands first, with everything in it, because a reader multiplies it. Beside it stands
    /// what the usual agent takes, as the record has it. Where the layout gives a size that second figure is left out: the two
    /// would show what the engine allows for a size, which `Learned.sizeCorrection` keeps to itself.
    private func said(_ line: Takeoff.Line, _ agents: Takeoff.Agents, _ basis: Estimate.OnAgents, one units: [FanOut.Family: Double]) -> String {
        let family = basis.family, isOne = agents.count.highest == 1, each = isOne ? "it" : "each", Each = isOne ? "It" : "Each"
        let isMessage = agents.again != nil, noun = isMessage ? "message" : agents.kind == .pane ? "pane" : "agent"
        let kind = "usual \(isMessage ? "later message to \(family == .opus ? "an" : "a") \(family.name) agent" : "\(family.name) \(noun)") at \(basis.effort.rawValue)", usual = "your " + kind
        /// More briefs than agents at some count not known yet, so what each takes goes with their number and has no one figure.
        let isShared = basis.isFromBriefs && agents.count.lowest < agents.count.highest
        let shared = "There are \(agents.briefs.count) briefs for \(agents.count.said) \(noun)s"
        let price = one(units[family]!, family)
        /// What is in the price of one besides its work.
        let given = basis.given, counting = (isShared ? nil : self.counting(given, family, each: each)) ?? ""
        var said: [String] = [], isPriced = false
        switch agents.count {
        case .counted, .stated: break
        case .assumed(let count, let why): said.append("Their number is an assumption: \(count), \(reason(why)).")
        case .between(let low, let high, let why):
            said.append("Their number is not known yet: \(low) to \(high), \(reason(why)).\(isShared ? "" : " Each one takes \(price)\(counting).")")
            isPriced = !isShared
        }
        let stands = stands(basis.usual, line, family, basis.effort, noun: noun), usualPrice = one(basis.usual.units, family), times = Numbers.tenths(basis.times)
        func comes(_ words: String) { if !isPriced { said.append(words + counting + ".") } }
        if let size = agents.size {
            said.append("The layout takes \(each) as \(times) of \(usual): \(reason(size.why)).")
            comes("That comes to \(price)\(isOne ? "" : " each")")
            said.append(stands.alone(noun))
        } else if isShared {
            // One brief is one job, whatever the number of agents.
            let brief = one(given.work / max(1, Double(agents.briefs.count) / Double(agents.count.highest)), family), isUsual = brief == usualPrice
            said.append("\(shared), and where the briefs are more, each brief is taken as \(usual).\(isUsual ? "" : " Each brief comes to \(brief).")")
            said.append("That usual \(noun) takes \(stands.after(usualPrice))")
        } else if basis.isFromBriefs {
            said.append(basis.times == basis.times.rounded() ? "\(Each) has \(times) briefs, so it is taken as \(times) of \(usual)." : "\(shared), so each is taken as \(times) of \(usual).")
            comes("That comes to \(price)\(isOne ? "" : " each")")
            said.append("That usual \(noun) takes \(stands.after(usualPrice))")
        } else if price == usualPrice, counting.isEmpty {
            said.append("\(Each) is taken as \(isPriced ? stands.after(usual) : usual + ", " + stands.after(price))")
        } else {
            comes("\(Each) comes to \(price)")
            said.append("Your \(kind) takes \(stands.after(usualPrice))")
        }
        said += beside(given, each: each, isShared: isShared, isReadingMeasured: basis.isReadingMeasured)
        return said.joined(separator: " ")
    }

    /// A reason of the layout's as the end of a sentence.
    private func reason(_ why: String) -> String { EstimateText.inSentence(Takeoff.printed(why)) }

    /// Less than a twentieth of the agent is in its figure and changes no reader's mind.
    private func isWorthSaying(_ units: Double?, of given: OneAgent) -> Bool { units.map { $0 > 0 && $0 * 20 >= given.whole } ?? false }

    /// ", counting about 0.02% for what each carries from its start", or nothing. An agent whose requests are not on record has
    /// neither in its figure.
    private func counting(_ given: OneAgent, _ family: FanOut.Family, each: String) -> String? {
        guard given.carries != nil, given.reads != nil else { return nil }
        var parts: [String] = []
        if isWorthSaying(given.carries, of: given) { parts.append("\(one(given.carries!, family)) for what \(each) carries from its start") }
        if isWorthSaying(given.reads, of: given) { parts.append("\(one(given.reads!, family)) for what \(each) reads past what your usual agent reads") }
        return parts.isEmpty ? nil : ", counting " + FitText.list(parts)
    }

    /// What an agent is given beside its brief, when the price of one does not say it.
    private func beside(_ given: OneAgent, each: String, isShared: Bool, isReadingMeasured: Bool) -> [String] {
        var said: [String] = []
        if given.carries == nil || given.reads == nil {
            return ["What \(each) is given beside its brief is not in the figure: how many requests such agents make is not on record."]
        }
        if isShared, isWorthSaying(given.carries, of: given) { said.append("What \(each) carries from its start is in the figure.") }
        if isShared, isWorthSaying(given.reads, of: given) { said.append("What \(each) reads past what your usual agent reads is in the figure.") }
        if isReadingMeasured, given.reads == 0 { said.append("What \(each) reads is within what your usual agent reads.") }
        return said
    }

    /// What a usual agent stands on: a mean of so many, or for an effort with few on record a sentence that says what the figure
    /// leans on.
    private struct Stands {
        let isMean: Bool, words: String

        /// "about 0.16%: the mean of the latest 10.", "about 0.05%. You have run none at low, so ..."
        func after(_ figure: String) -> String { figure + (isMean ? ": " : ". ") + words }

        /// "That usual agent is the mean of the latest 10.", with no figure.
        func alone(_ noun: String) -> String { isMean ? "That usual \(noun) is \(words)" : words }
    }

    private func stands(_ usual: UsualAgent, _ line: Takeoff.Line?, _ family: FanOut.Family?, _ effort: FanOut.Effort, noun: String) -> Stands {
        let on = usual.stands, type = line?.agents?.type.map { Takeoff.printed($0, most: 40) }
        var ofType = ""
        if let of = on.ofType, let type {
            // The figure leans on the type, so it is not the plain mean of them all, and the sentence says so.
            ofType = of.count == 0 ? ", none of them of type \(type)" : ", leaning to \(of.isAmongOwn ? "the \(of.count) of them" : "your latest \(of.count)") of type \(type)"
        }
        let long = line?.agents?.minutes.map { " that ran \(FitText.minutes(Double($0) / 2)) or more" } ?? ""
        // With ten at no effort and every one at this effort, what it leans on is themselves.
        let isAll = on.leansOn == .everyEffort(count: on.own)
        if let lean = on.leansOn, !isAll {
            let run = "You have \(noun == "message" ? "sent" : "run") \(on.own == 0 ? "none" : "\(on.own)") at \(effort.rawValue)\(long)\(on.own == 0 ? "" : ofType), so this leans on your "
            func latest(_ count: Int) -> String { count == UsualAgent.most ? "latest \(count)" : "\(count)" }
            switch lean {
            case .effort(let near, let count, let steps):
                return Stands(isMean: false, words: "\(run)\(latest(count)) at \(near.rawValue), moved by \(steps == 1 ? "a usual step" : "\(steps) usual steps") between efforts.")
            case .everyEffort(let count):
                return Stands(isMean: false, words: "\(run)\(latest(count)) \(noun == "message" ? "such " : family.map { $0.name + " " } ?? "")\(noun)s at every effort.")
            }
        }
        let minutes = usual.minutes.map(Numbers.minutes) ?? ""
        let brief = usual.briefChars.map { " on a brief of \(Numbers.characters($0)) characters" } ?? ""
        let shape = (usual.isShapeTheirs ? usual.shape : nil).map { ", with \(Numbers.many(Whole.points($0.requests), "request")) in \(minutes)\(brief)" } ?? ", which ran \(minutes)"
        return Stands(isMean: true, words: "the mean of the \(isAll ? "\(on.own) on record" : "latest \(on.own)")\(long)\(ofType)\(shape).")
    }

    private func said(_ basis: Estimate.OnRequests) -> String {
        let session = basis.session
        var said = ["The layout takes it as \(Numbers.tenths(basis.size.times)) of your usual \(session.family.name) agent at \(session.effort.rawValue): \(reason(basis.size.why)).",
                    Self.requests(basis.usual, like: session) + " to make as many for the same work, each re-reading its context, which is \(Numbers.tokens(Double(session.context))) now."]
        if basis.reads > 0 {
            said.append("What it reads past what so many requests bring in anyway adds \(one(basis.reads, session.family)).")
        } else if basis.isReadingMeasured {
            said.append("What it reads is within what so many requests bring in anyway.")
        }
        return said.joined(separator: " ")
    }

    /// "Such an agent makes about 20 requests, and this session is taken", and where few at the effort say theirs, what the number leans on.
    private static func requests(_ usual: Ladder.Requests, like session: CallingSession) -> String {
        let count = "about \(Numbers.many(Whole.points(usual.count), "request"))", effort = session.effort.rawValue, (own, ended) = (usual.stands.own, usual.ended)
        let every = usual.isEveryModel ? "Fewer than five \(session.family.name) agents of yours have their requests on record, so its requests are those of agents of every model. " : ""
        func latest(_ count: Int) -> String { count == UsualAgent.most ? "latest \(count)" : "\(count)" }
        let leansOn: String? = switch usual.stands.leansOn {
        case nil: nil
        // With ten at no effort and every one at this effort, they lean on themselves.
        case .everyEffort(own)?: nil
        case .effort(let near, let count, _)?: "\(latest(count)) at \(near.rawValue)"
        case .everyEffort(let count)?: "\(latest(count)) at every effort"
        }
        guard let leansOn else { return every + "Such an agent makes \(count), and this session is taken" }
        let few = own == 0 ? "none" : "\(own)", have = "\(few) \(own < 2 ? "has its" : "have their") requests on record"
        let run = usual.isEveryModel ? "Of those at \(effort), \(have)" : own == ended ? "You have run \(few) at \(effort)" : "Of your \(latest(ended)) at \(effort), \(have)"
        return every + "\(run), so \(own == 0 ? "its requests are" : "its requests lean on") those of your \(leansOn): \(count). This session is taken"
    }

    private func said(_ basis: Estimate.OnHabits) -> String {
        let handling = basis.handling, counts = basis.launched
        /// Agents of one launch whose reports arrive alone.
        let alone = handling.launches.filter { !$0.isWorkflow }.map { $0.lines.filter(\.isAlone).reduce(0) { $0 + counts[$1.place] } }.filter { $0 > 0 }
        let most = SessionHabits.mostAgents
        var said: [String] = []
        // The agents are whole before the requests are worked out from them, so the sentence is a habit on record.
        if let largest = alone.max().map({ Double(Whole.points($0)) }) {
            let requests = Whole.points(handling.requestsEach * min(largest, most)), agents = largest >= most ? "four agents or more" : Numbers.few(largest)
            said.append(handling.isAssumed
                ? "Taken as \(Numbers.many(requests, "request")) in that time, an assumption: too few launches of yours are on record."
                : "When agents report one at a time, your sessions make about \(Numbers.many(requests, "request")) in that time for \(agents).")
        }
        if handling.launches.contains(where: { !$0.isWorkflow && $0.lines.contains { !$0.isAlone && counts[$0.place] > 0 } }) {
            said.append("Reports that come back together are read in one request.")
        }
        if handling.launches.contains(where: \.isWorkflow) { said.append("A workflow wakes the session once, at its end.") }
        if handling.launches.count > 1 {
            said.append("The layout has \(handling.launches.count) launches, so it is about \(Numbers.many(Whole.points(basis.requests), "request")) here.")
        }
        // Beside work of the session's own, which says its size and its requests, the price of one would show what is allowed for a size.
        let isBesideOwnWork = on.estimate.lines.contains { if case .session = $0.basis { true } else { false } }
        said.append("Each re-reads the context, which is \(Numbers.tokens(handling.request.context)) now\(isBesideOwnWork ? "" : ", and takes \(one(handling.request.units, basis.family))").")
        if !basis.saysBriefs { said.append("How long your briefs are is not on record, so writing them is not in the figure.") }
        if !basis.saysReports { said.append("How long reports are is not on record, so only the requests that read them are in the figure.") }
        return said.joined(separator: " ")
    }

    /// The rate, and the lines whose later work the layout says itself.
    private func said(later rate: Double) -> String {
        var back: [String] = []
        for case let again? in on.estimate.takeoff.lines.map({ $0.agents?.again }) where !back.contains(again.said) { back.append(again.said) }
        return "On your record, what agents were asked later took \(Whole.points(100 * rate))% of what their launches took."
            + (back.isEmpty ? "" : " What goes back to \(FitText.list(back)) is a part of its own, and not in this one.")
    }

    // MARK: - The whole

    /// "What moves the range most: how far builders run past the usual agent."
    var movers: String {
        "What moves the range most: " + on.movers.map { place in
            let line = on.estimate.takeoff.lines[place]
            switch line.work {
            case .agents(let agents):
                let spread = on.estimate.lines[place].spread!
                // Briefs that outnumber the agents are as many jobs at any count, and then their number hardly moves the line.
                let isByCount = (on.ofWeek(spread.high) ?? 0) > 1.05 * (on.ofWeek(spread.low) ?? 0)
                let called = line.does == nil ? "the " + agents.who : line.id.said
                if isByCount {
                    return agents.again.map { "how many messages go back to \($0.said)" } ?? "how many \(called) there are"
                }
                return "how far \(called) \(agents.count.highest == 1 ? "runs" : "run") past the usual \(agents.again == nil ? agents.kind == .pane ? "pane" : "agent" : "message")"
            case .session: return "how large \(line.id.said) turns out in this session"
            case .added: return line.id == .handling ? "how many requests this session makes while agents run" : "how much agents are asked after their first report"
            }
        }.joined(separator: ", then ") + "."
    }

    /// "Of this estimate, 82% stands on your usual agents and 18% on how your sessions work."
    var standsOn: String {
        var usual = 0.0, assumed = 0.0, habits = 0.0
        for (place, percent) in percents {
            let line = on.estimate.takeoff.lines[place]
            switch line.work {
            case .agents(let agents):
                guard case .agents(let basis) = on.estimate.lines[place].basis else { continue }
                if agents.count.isKnown, basis.times == 1 { usual += percent } else { assumed += percent }
            case .session: assumed += percent
            case .added: habits += percent
            }
        }
        let whole = usual + assumed + habits
        let classes = [(usual, "on your usual agents"), (assumed, "on what the layout assumes or does not know yet"), (habits, "on how your sessions work")]
            .filter { $0.0 > 0 }
        guard classes.count > 1 else { return "All of this estimate stands \(classes.first?.1 ?? "on what the layout says")." }
        let said = classes.enumerated().map { place, one in
            let share = 100 * one.0 / whole
            return "\(share < 0.5 ? "under 1" : "\(Whole.points(share))")% \(place == 0 ? "stands " : "")\(one.1)"
        }
        return "Of this estimate, \(FitText.list(said))."
    }
}
