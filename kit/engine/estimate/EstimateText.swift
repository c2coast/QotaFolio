import Foundation

/// An estimate as Claude reads it, cold: the share of each visible Claude account's limits that a laid-out body of work is
/// likely to take, with its range, where the usage goes line by line, what moves the range, and what every figure stands on.
///
/// Its figures are percents of the person's limits. It says no price, warns of nothing and tells the reader to do nothing:
/// whether the work should be laid out otherwise is the reader's own question. A figure that is not known is said to be so
/// in its place, with the reason, and never left out in silence. An account's heading, its troubles, what is left and
/// whether the work fits are in the words of `UsageText` and `FitText`.
public enum EstimateText {
    public static func text(_ estimate: Estimate, on accounts: EstimateAccounts) -> String {
        let made = "QotaFolio's estimate at \(accounts.moment(accounts.words.now)): \(Takeoff.printed(estimate.takeoff.name)),"
            + " laid out in \(EstimateNumbers.many(estimate.lines.count, "part"))."
        if let none = accounts.none { return made + " " + none }
        let on = accounts.listed.map { (account: $0, estimate: accounts.on($0, estimate)) }
        // The parts are shown, and numbered, on the first account that has a figure.
        let shown = on.first { !$0.estimate.figured.isEmpty }, parts = shown.map { EstimateParts($0.estimate, name: $0.account.name) }

        var lines = [made + " Each percent is a share of that limit.", ""]
        for (account, estimate) in on {
            lines.append(accounts.heading(account))
            lines += (rows(estimate, accounts, account, parts) + accounts.troubles(account) + (parts.map { unknown(estimate, $0) } ?? [])).map { "  " + $0 }
            lines.append("")
        }
        if let parts {
            lines += parts.said + [""] + ending(estimate, parts)
        } else {
            lines.append(notKnown(on.map(\.estimate)))
        }
        return (lines + [accounts.whose, shown.flatMap { narrows($0.estimate, accounts, $0.account) }].compactMap(\.self)).joined(separator: "\n")
    }

    /// When the estimate gets better, where that is worth waiting for: the top of the range passes a third of what is left of a week. The
    /// session's limit does not count, because the line would then stand under nearly every answer. Some line has two agents or more: a
    /// reading sizes the rest of a line from its own agents that ended, and never from another line's.
    private static func narrows(_ on: EstimateOnAccount, _ accounts: EstimateAccounts, _ account: Account) -> String? {
        let hasOthers = on.estimate.takeoff.lines.compactMap(\.agents).contains { $0.again == nil && $0.count.highest > 1 }
        let isWide = accounts.limits(account, of: on.estimate.families).contains { kind, read in
            guard kind != .session, let read, let whole = on.whole(of: kind) else { return false }
            return LimitLeft(read, accounts.words).isPastAThird(whole.range.upperBound)
        }
        return hasOthers && isWide ? "Asked for again as its agents end, this estimate sizes the rest from what they took, and the range narrows." : nil
    }

    // MARK: - An account

    /// A row for the week, for the own week of each model that has work in the estimate, and for the session's limit.
    private static func rows(_ on: EstimateOnAccount, _ accounts: EstimateAccounts, _ account: Account, _ parts: EstimateParts?) -> [String] {
        let figured = Set(on.figured), missing = on.estimate.lines.indices.filter { !figured.contains($0) }
        let without = figured.isEmpty ? "" : parts.map { $0.without(missing) } ?? ""
        return accounts.limits(account, of: on.estimate.families).map { kind, read in
            row(kind, on.whole(of: kind), read: read, without: without, isUnmeasured: !figured.isEmpty, accounts.words)
        }
    }

    /// "Weekly, takes about 1.4% (0.7 to 2.8%). 95% is left until Fri 13:00, so it fits." With no figure it says what is left
    /// alone. `isUnmeasured`: the work has a figure, and what it is of this limit is not known yet.
    /// `work`: what takes it, when that is not all of the work.
    static func row(
        _ kind: Limit.Kind, _ whole: (likely: Double, range: ClosedRange<Double>)?, read limit: Limit?, without: String, isUnmeasured: Bool, _ words: TimeWords, work: String = ""
    ) -> String {
        guard let limit else {
            guard let whole else { return "\(kind.title), what is left has not been read." }
            return "\(kind.title), \(work)\(takes(whole))\(without). What is left has not been read."
        }
        let left = LimitLeft(limit, words)
        guard let whole else {
            return "\(kind.title), \(left.said)" + (isUnmeasured ? ", and what the work takes of it is not known yet." : ".")
        }
        let verdict = left.verdict(likely: whole.likely, higher: whole.range.upperBound)
        // A part with no figure can be the largest, so only what is counted can be said to fit.
        let what = without.isEmpty || verdict.hasPrefix("does not") ? "it" : "what is counted"
        return "\(kind.title), \(work)\(takes(whole))\(without). \(left.said), so \(what) \(verdict)."
    }

    private static func takes(_ whole: (likely: Double, range: ClosedRange<Double>)) -> String {
        "takes " + EstimateNumbers.about(whole.likely, whole.range)
    }

    /// Why parts have no figure on this account, for those that have their work: too little of a model to say what a point takes.
    private static func unknown(_ on: EstimateOnAccount, _ parts: EstimateParts) -> [String] {
        let lines = on.estimate.lines.indices.filter { !on.unpriced($0).isEmpty }
        guard !lines.isEmpty else { return [] }
        return [unknown(on.figured.isEmpty ? "this work" : parts.called(lines), FanOut.Family.allCases.filter { family in lines.contains { on.unpriced($0).contains(family) } })]
    }

    /// `families`: the models of the work that have no price on the account.
    static func unknown(_ work: String, _ families: [FanOut.Family]) -> String {
        "What \(work) takes here is not known yet: too little \(FitText.list(families.map(\.name))) work is on"
            + " record on this account, and the figure comes as Claude Code does more of it here."
    }

    /// That no account listed has a figure, with what is missing, each said once.
    static func notKnown(_ accounts: [EstimateOnAccount], _ work: String = "this work takes") -> String {
        var missing: [String] = []
        for case .none(let why) in accounts.flatMap(\.estimate.lines).map(\.basis) where !missing.contains(why.said) { missing.append(why.said) }
        // A line has no figure anywhere here, so each lacks a model's price on every account.
        let families = FanOut.Family.allCases.filter { family in
            !accounts.isEmpty && accounts.allSatisfy { on in on.estimate.lines.indices.contains { on.unpriced($0).contains(family) } }
        }
        if !families.isEmpty { missing.append("no account above has enough \(FitText.list(families.map(\.name))) work on record") }
        return "What \(work) is not known yet: \(FitText.list(missing)), and the record fills as Claude Code works."
    }

    // MARK: - What it stands on

    private static func ending(_ estimate: Estimate, _ parts: EstimateParts) -> [String] {
        let isSonnet = estimate.lines.contains { $0.likely?[.sonnet] != nil }
        return [parts.movers, notCounted(estimate), parts.standsOn,
                "A usual agent is the mean of your latest at that model and effort, whatever work they were given."
                    + (estimate.takeoff.isHeadCount ? " Nothing of the work was read." : "")]
            + EstimateRange(estimate).said
            + [rate(isSonnet: isSonnet)]
    }

    static func rate(isSonnet: Bool) -> String { "Percents are at the rate each account has lately counted such work." + (isSonnet ? " " + FitText.sonnetRate : "") }

    /// So many of a list by name, and then how many more there are.
    static func some(_ items: [String]) -> String {
        FitText.list(items.prefix(mostFiles) + (items.count > mostFiles ? ["\(items.count - mostFiles) more"] : []))
    }

    /// The most files of one kind that are said by name.
    private static let mostFiles = 8

    /// What the layout says it leaves out, then what the program could not count.
    private static func notCounted(_ estimate: Estimate) -> String {
        let not = estimate.notCounted
        var items = estimate.takeoff.leftOut.map { inSentence(Takeoff.printed($0)) }
        items += not.unmeasured.prefix(mostFiles).map { "\(Takeoff.printed($0.path)) (\($0.why.rawValue))" }
        if not.unmeasured.count > mostFiles { items.append("\(not.unmeasured.count - mostFiles) more that could not be measured") }
        if !not.unnamed.isEmpty {
            items.append("\(EstimateNumbers.many(not.unnamed.count, "file")) of the source that no part names (\(some(not.unnamed.map { Takeoff.printed($0) })))")
        }
        if let nested = not.nested, nested >= 0.05 {
            items.append("agents that these agents launch themselves, which came to \(Whole.points(100 * nested))% of your past agents' own work")
        }
        items.append("any use of the account outside this work")
        return "Not counted: " + (items.count == 1 ? items[0] : items.dropLast().joined(separator: ", ") + ", and " + items.last!) + "."
    }

    /// One of the text's own sentences after words that lead it in.
    static func opened(_ words: String) -> String { words.prefix(1).lowercased() + words.dropFirst() }

    /// A sentence of the layout inside one of the text's: no full stop, and no capital that only opened it.
    static func inSentence(_ words: String) -> String {
        let bare = words.hasSuffix(".") && !words.hasSuffix("..") ? String(words.dropLast()) : words
        guard let second = bare.dropFirst().first, second.isLowercase else { return bare }
        return bare.prefix(1).lowercased() + bare.dropFirst()
    }
}

extension Estimate.Missing {
    /// The reason inside a sentence.
    var said: String {
        switch self {
        case .tooFew(let family, let kind, let shortest):
            switch kind {
            case .agents: "fewer than five \(family.name) agents\(shortest > 0 ? " that ran \(FitText.minutes(shortest)) or more" : "") are on record"
            case .panes: "fewer than five \(family.name) panes are on record"
            case .messages: "fewer than five later messages to \(family.name) agents are on record"
            }
        case .noSize: "the layout does not say how large this session's own work is"
        case .noSession: "the model, effort or context of the session that asks is not known"
        case .tooFewTurns: "fewer than five turns of your sessions are on record"
        case .tooFewAgents: "fewer than five agents have their requests on record"
        }
    }
}
