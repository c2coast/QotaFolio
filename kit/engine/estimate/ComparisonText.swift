import Foundation

/// Two layouts of one work as Claude reads them, cold: what each part takes in both, how far apart the two are and how near that
/// is, which size would turn their order round, and what no record tells.
///
/// It says no layout is better and tells the reader to do nothing. An account's rows, whether work fits, what a range stands
/// on and why a part has no figure are in the words of `EstimateText`.
public enum ComparisonText {
    public static func text(_ comparison: Comparison, on accounts: EstimateAccounts) -> String {
        let made = "QotaFolio's comparison at \(accounts.moment(accounts.words.now)): \(Takeoff.printed(comparison.first.takeoff.name)), as first laid out and as changed."
        if let none = accounts.none { return made + " " + none }
        let on = accounts.listed.map { (account: $0, both: ComparisonOnAccount(comparison, on: $0, accounts)) }
        guard let shown = on.first(where: { one in Comparison.Side.allCases.contains { !one.both[$0].figured.isEmpty } }) else {
            return ([made, "", EstimateText.notKnown(on.flatMap { one in Comparison.Side.allCases.map { one.both[$0] } }, "either layout takes")]
                + [accounts.whose].compactMap(\.self)).joined(separator: "\n")
        }
        let said = Said(comparison: comparison, on: shown.both)
        let limits = accounts.limits(shown.account, of: comparison.first.families.union(comparison.changed.families))
        var lines = [made + " Each percent is a share of \(shown.account.name)'s week.", ""] + EstimateTable.said(said.table(limits.map(\.kind))) + [""]
        lines += limits.map { said.fits($0.kind, $0.read, accounts.words) } + on.filter { $0.account != shown.account }.map { said.other($0.account.name, $0.both) }
        if !said.who.isEmpty { lines += ["", "Who does what:"] + said.who.map { "  " + $0 } }
        lines += [""] + said.order + said.closing + [accounts.whose].compactMap(\.self)
        return lines.joined(separator: "\n")
    }

    /// The sentences of one comparison on the account it is shown on.
    private struct Said {
        typealias Side = Comparison.Side
        typealias Pair = Comparison.Pair

        let comparison: Comparison
        let on: ComparisonOnAccount

        // MARK: - Names

        /// An id inside a sentence stands in quotation marks. The added lines have words of their own.
        private func called(_ pairs: [Pair]) -> String { FitText.list(pairs.map(called)) }
        private func called(_ pair: Pair) -> String { if case .layout = pair.id { "\"\(pair.id.said)\"" } else { pair.id.said } }

        private func side(_ side: Side) -> String { side == .first ? "in the first" : "as changed" }

        // MARK: - The table

        /// The layout's own parts, the largest first and those with no figure last, then the added ones, then the whole of each limit.
        func table(_ limits: [Limit.Kind]) -> [[String]] {
            let own = comparison.pairs.enumerated().filter { !isAdded($1) }
                .sorted { (isMissing($1.element) ? -1 : on.most($1.element), $0.offset) < (isMissing($0.element) ? -1 : on.most($0.element), $1.offset) }.map(\.element)
            let parts = (own + comparison.pairs.filter(isAdded)).map { pair in [label(pair)] + Side.allCases.map { cell(on.share(pair, $0)) } + [note(pair)] }
            let wholes = limits.compactMap { kind -> [String]? in
                let cells = Side.allCases.map { whole(kind, $0) }
                // A limit whose points have no known measure yet has no row, and the sentence under the table says so.
                return cells.allSatisfy { $0 == nil } ? nil : ["The whole" + (kind == .week ? "" : ", of the \(kind.title) limit")] + cells.map { $0 ?? "none" }
            }
            return [["", "first", "as changed"]] + parts + wholes
        }

        private func isAdded(_ pair: Pair) -> Bool { pair.id == .handling || pair.id == .later }
        private func isMissing(_ pair: Pair) -> Bool { Side.allCases.contains { on.share(pair, $0) == .notKnown } }

        private func label(_ pair: Pair) -> String {
            switch pair.id {
            case .handling: "This session's own turns"
            case .later: "What agents are asked later"
            // Two that are not the same agents have no one label, and are told apart under the table.
            case .layout: pair.first != nil && pair.changed != nil && !comparison.isSameWork(pair)
                ? pair.id.said : (comparison.line(pair, .first) ?? comparison.line(pair, .changed))!.label
            }
        }

        private func cell(_ share: ComparisonOnAccount.Share) -> String {
            switch share {
            case .none: "none"
            case .notKnown: "not known"
            case .percent(let percent): EstimateNumbers.percent(percent)
            }
        }

        private func note(_ pair: Pair) -> String {
            if comparison.isSame(pair) { return "the same" }
            guard comparison.isSameWork(pair), let first = comparison.line(pair, .first)?.agents?.count, let changed = comparison.line(pair, .changed)?.agents?.count else { return "" }
            // A number that is not known yet has no difference that is one number.
            guard first.lowest == first.highest, changed.lowest == changed.highest else { return "\(changed.said) as changed" }
            return first.lowest > changed.lowest ? "\(first.lowest - changed.lowest) fewer" : "\(changed.lowest - first.lowest) more"
        }

        /// Nil where nothing counts in the limit, or its measure is not known.
        private func whole(_ kind: Limit.Kind, _ side: Side) -> String? {
            guard let whole = on[side].whole(of: kind) else { return on[side].figured.isEmpty && !on.missing(side).isEmpty ? "not known" : nil }
            return EstimateNumbers.whole(whole.likely, whole.range) + without(on, side)
        }

        private func without(_ on: ComparisonOnAccount, _ side: Side) -> String {
            let missing = on.missing(side)
            return missing.isEmpty ? "" : " without \(called(missing))"
        }

        // MARK: - The limits

        /// "Weekly, 95% is left until Fri 13:00, so either fits."
        func fits(_ kind: Limit.Kind, _ read: Limit?, _ words: TimeWords) -> String {
            guard let read else { return "\(kind.title), what is left has not been read." }
            let left = LimitLeft(read, words)
            let verdicts = Side.allCases.compactMap { side in
                on[side].whole(of: kind).map { (side: side, verdict: left.verdict(likely: $0.likely, higher: $0.range.upperBound), isPart: !on.missing(side).isEmpty) }
            }
            guard !verdicts.isEmpty else { return "\(kind.title), \(left.said), and what the work takes of it is not known yet." }
            if verdicts.count == 2, verdicts.allSatisfy({ $0.verdict == "fits" }) {
                return "\(kind.title), \(left.said), so \(verdicts.contains(where: \.isPart) ? "what is counted of either" : "either") fits."
            }
            return "\(kind.title), \(left.said), so " + verdicts.map { one in
                // A part with no figure can be the largest, so only what is counted can be said to fit.
                let isPart = one.isPart && !one.verdict.hasPrefix("does not")
                return (one.side == .first ? isPart ? "what is counted of the first" : "the first" : isPart ? "what is counted as changed" : "as changed it") + " " + one.verdict
            }.joined(separator: ", and ") + "."
        }

        /// "On Venture's week: about 2% in the first, and about 1.4% as changed."
        func other(_ name: String, _ other: ComparisonOnAccount) -> String {
            "On \(name)'s week: " + Side.allCases.map { one in
                let whole = other[one].whole(of: .week)
                return (whole.map { EstimateNumbers.about($0.likely) + without(other, one) } ?? (comparison[one].lines.isEmpty ? "nothing" : "not known")) + " " + side(one)
            }.joined(separator: ", and ") + "."
        }

        // MARK: - Who does what

        var who: [String] {
            func alone(_ side: Side) -> [String] {
                comparison.pairs.compactMap { pair in
                    guard !isAdded(pair), pair[side.other] == nil, let line = comparison.line(pair, side) else { return nil }
                    return "Only \(self.side(side)): \(line.headline)."
                }
            }
            return alone(.first) + alone(.changed) + comparison.pairs.filter { !isAdded($0) }.flatMap(both) + [requests].compactMap(\.self)
        }

        /// What is not the same of a part that stands in both, and then what it does where that is not the same.
        private func both(_ pair: Pair) -> [String] {
            guard let first = comparison.line(pair, .first), let changed = comparison.line(pair, .changed) else { return [] }
            var said: [String] = []
            if !comparison.isSameWork(pair) {
                let who = Self.told(first, changed)
                var line = who.first == who.changed ? "\(pair.id.said): what \(first.agents == nil ? "it reads or is asked" : "each is handed or reads") is not the same in the two."
                    : "\(pair.id.said): \(who.first) in the first, \(who.changed) as changed."
                if let times = on.sameTokens(pair), let there = comparison.model(changed)?.family.name, let here = comparison.model(first)?.family.name {
                    line += " The same tokens on \(there) would come to \(EstimateNumbers.times(times, what: "what they do on \(here)"))."
                }
                said.append(line)
            }
            let does = (Self.does(first), Self.does(changed))
            if does.0 != does.1 { said.append("\(pair.id.said): \(does.0) in the first, and \(does.1) as changed.") }
            return said
        }

        private static func does(_ line: Takeoff.Line) -> String { EstimateText.inSentence(Takeoff.printed(line.does ?? "")) }

        /// "1 Opus agent at high" and "1 Sonnet agent at medium", each with what else tells the two apart.
        private static func told(_ first: Takeoff.Line, _ changed: Takeoff.Line) -> (first: String, changed: String) {
            func told(_ line: Takeoff.Line, _ other: Takeoff.Line) -> String {
                guard let agents = line.agents else { return "this session's own work" + (other.own != nil && line.size != other.size ? size(line) : "") }
                guard let others = other.agents else { return agents.who }
                return agents.who + (agents.type == others.type ? "" : agents.type.map { " of type \(Takeoff.printed($0, most: 40))" } ?? " of no type")
                    + (agents.kind == others.kind || agents.kind != .workflow ? "" : " in a workflow")
                    + (line.size == other.size ? "" : size(line)) + (agents.briefs.count == others.briefs.count ? "" : " with \(EstimateNumbers.many(agents.briefs.count, "brief"))")
            }
            func size(_ line: Takeoff.Line) -> String { line.size.map { " of size \(EstimateNumbers.tenths($0))" } ?? " of no size" }
            return (told(first, changed), told(changed, first))
        }

        /// "This session makes about 4 requests while agents run in the first, and about 16 as changed."
        private var requests: String? {
            let made = Side.allCases.map { side -> Int? in
                for case .handling(let habits) in comparison[side].lines.map(\.basis) { return Whole.points(habits.requests) }
                return nil
            }
            func about(_ count: Int) -> String { "about \(EstimateNumbers.many(count, "request")) while agents run" }
            switch (made[0], made[1]) {
            case (let first?, let changed?): return first == changed ? nil : "This session makes \(about(first)) in the first, and about \(changed) as changed."
            case (let first?, nil): return isKnown(.changed) ? "This session makes \(about(first)) in the first, and launches none as changed." : nil
            case (nil, let changed?): return isKnown(.first) ? "This session makes \(about(changed)) as changed, and launches none in the first." : nil
            case (nil, nil): return nil
            }
        }

        /// Whether a side with no requests of the session's has none, and not a figure that is missing.
        private func isKnown(_ side: Side) -> Bool { !comparison[side].lines.contains { $0.line == .handling } }

        // MARK: - The order

        /// How the two stand, what would turn that round, and what no record tells.
        var order: [String] {
            let unordered = on.unordered
            guard unordered.isEmpty else {
                let why = unordered.flatMap { pair in Side.allCases.compactMap { reason(pair, $0) } }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                return ["Which takes less is not said, because \(called(unordered)) \(unordered.count == 1 && unordered[0].id != .handling ? "has" : "have") no figure: \(FitText.list(why))."]
            }
            let (a, b) = (on.alone(.first), on.alone(.changed))
            guard a > 0 || b > 0 else {
                return [on.canTurn ? "The two layouts are likely to take the same. A number is not known yet, so either can come out the dearer." : "Nothing in the two layouts differs in what it takes."] + unproven
            }
            let (first, changed) = (on.whole(.first), on.whole(.changed))
            var stands: [String] = []
            // A first that takes nothing has no part or multiple of it.
            if first > 0 {
                let counted = on.missing(.first).isEmpty ? "As changed comes to " : "What is counted as changed comes to "
                // Two that print alike still have an order, which the sentences after this one speak of.
                let nearly = EstimateNumbers.factor(changed / first) != "1" ? "" : Comparison.isLess(changed, first) ? ", a little less" : Comparison.isLess(first, changed) ? ", a little more" : ""
                stands.append(counted + EstimateNumbers.times(changed / first, what: "the first") + nearly + ".")
            }
            if a > 0, b > 0 {
                let apart = EstimateNumbers.factor(max(a, b) / min(a, b))
                stands.append("Without what is the same in both, the two " + (apart == "1" ? "come to about the same." : "stand \(apart) times apart."))
                if on.canTurn { stands.append("At that distance the order can still come out the other way round.") }
            } else {
                stands.append((b > 0 ? "The first has nothing that the work as changed does not have" : "As changed has nothing that the first does not have")
                    + ", and \(on.canTurn ? "is likely to have " : "")less of it.")
                if on.canTurn { stands.append("A number is not known yet, so the order can come out the other way round.") }
            }
            return [stands.joined(separator: " ")] + unproven
        }

        private var unproven: [String] {
            var said = [on.turn.map(turn), ownWork].compactMap(\.self)
            for side in [Side.changed, .first] {
                let fewer = on.fewer(side)
                if !fewer.isEmpty {
                    let what = fewer.map { (comparison.line($0, side)?.agents?.again == nil ? "" : "messages in ") + called($0) }
                    said.append("There are fewer \(FitText.list(what)) \(self.side(side)), and that takes less if each does what it does \(self.side(side.other)).")
                }
            }
            if let noSizes { said.append(noSizes) }
            for pair in comparison.pairs where comparison.isOfAnotherUsual(pair) {
                said.append("\(called(pair)) says the size it had, \(EstimateNumbers.tenths(comparison.line(pair, .changed)!.size!)), against another usual agent than in the first.")
            }
            if on.isOnOtherModels { said.append("Your usual agent of each was given other work, so these figures do not say what the same work takes on another model or effort.") }
            return said + ["Whether both layouts do the same work, and how large each part is, is their own word. No past work tests that."]
        }

        private func reason(_ pair: Pair, _ side: Side) -> String? {
            guard let place = pair[side], on.share(pair, side) == .notKnown else { return nil }
            if case .none(let why) = comparison[side].lines[place].basis { return why.said }
            return "too little \(FitText.list(on[side].unpriced(place).map(\.name))) work is on record on this account"
        }

        private func turn(_ turn: ComparisonOnAccount.Turn) -> String {
            let agents = comparison.line(turn.pair, turn.side)?.agents
            let which = turn.isInBoth ? ", \(side(turn.side))," : ""
            let part = turn.isByCount && agents?.count.highest != 1 ? "each of the \(agents!.count.said) \(called(turn.pair))" : called(turn.pair)
            let usual = agents?.again != nil ? "usual later message" : agents?.kind == .pane ? "usual pane" : "usual agent"
            return "The order turns round once \(part)\(which) is \(EstimateNumbers.tenths(turn.size)) of your \(usual) or \(turn.isOrLess ? "less" : "more"),"
                + " where the layout says \(EstimateNumbers.tenths(turn.said))."
        }

        /// What a figure of the session's own work rests on, where a reader weighs it against agents. An agent's context is gone when it
        /// ends, and this session's is not.
        private var ownWork: String? {
            guard let own = on.ownWork else { return nil }
            let left = own.compactMap { one -> String? in
                let leaves = one.work.compactMap(\.leaves)
                guard leaves.count == one.work.count else { return nil }
                let tokens = leaves.reduce(0, +), most = OneAgent.mostTokens
                return (tokens > most ? "over \(EstimateNumbers.tokens(most))" : "\(tokens < 1000 ? "" : "about ")\(EstimateNumbers.tokens(tokens))") + (own.count > 1 ? " \(side(one.side))" : "")
            }
            let usual = own[0].work[0].usual, requests = usual.said(like: own[0].work[0].session)
            // Where the number is that of another effort, the agents are not called those of the session's own.
            let agents = requests.areLeaning ? "usual agents" : usual.isEveryModel ? "usual agents of every model at its own effort" : "usual agents of its own model and effort"
            return "This session is taken to make as many requests as your \(agents), and no past work tests that." + (requests.areLeaning ? " \(requests.words)." : "")
                + (left.count == own.count ? " What that work leaves in this session's context, \(FitText.list(left)), is re-read by every later request here, and no figure has it." : "")
        }

        /// That a usual agent stands for each part that differs, when none of them says how large its work is.
        private var noSizes: String? {
            let differing = comparison.pairs.filter { !comparison.isSame($0) }.flatMap { pair in Side.allCases.compactMap { comparison.line(pair, $0) } }
            let agents = differing.compactMap(\.agents).filter { $0.again == nil }
            guard !agents.isEmpty, differing.allSatisfy({ $0.size == nil }), !agents.contains(where: \.isFromBriefs) else { return nil }
            let isAnySized = Side.allCases.contains { comparison[$0].takeoff.lines.contains { $0.size != nil } }
            return (isAnySized ? "Of what differs, neither layout" : "Neither layout") + " says how large an agent's work is, so each is taken as a usual one, and fewer agents read as less work."
        }

        // MARK: - What it stands on

        var closing: [String] {
            var said: [String] = []
            let unmeasured = Side.allCases.flatMap { comparison[$0].notCounted.unmeasured }.reduce(into: [String]()) { said, one in
                let one = "\(Takeoff.printed(one.path)) (\(one.why.rawValue))"
                if !said.contains(one) { said.append(one) }
            }
            if !unmeasured.isEmpty { said.append("In no figure: \(EstimateText.some(unmeasured)).") }
            let isSonnet = Side.allCases.contains { comparison[$0].families.contains(.sonnet) }
            return said + EstimateRange(comparison.first).beside(EstimateRange(comparison.changed)).said + (isSonnet ? [FitText.sonnetRate] : [])
        }
    }
}
