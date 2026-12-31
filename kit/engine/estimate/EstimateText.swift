import Foundation

/// An estimate as Claude reads it, cold: the share of each visible Claude account's limits that a laid-out body of work is
/// likely to take, with its range, where the usage goes line by line, what moves the range, and what every figure stands on.
///
/// Its figures are percents of the person's limits. It says no price, warns of nothing and tells the reader to do nothing:
/// whether the work should be laid out otherwise is the reader's own question. A figure that is not known is said to be so
/// in its place, with the reason, and never left out in silence. An account's heading, its troubles, what is left and
/// whether the work fits are in the words of `UsageText` and `FitText`.
public enum EstimateText {
    /// - `accounts`: the ones the person sees, in the panel's order. `hidden` ones are not listed.
    /// - `readings`: each account's, for what is left now. `record` says what a point of each has lately taken.
    public static func text(
        _ estimate: Estimate, _ accounts: [Account], hidden: [Account], readings: [[SentReading]], askings: [Asking],
        record: WorkRecord, words: TimeWords, sessionWeek: SessionWeek?
    ) -> String {
        let made = "QotaFolio's estimate at \(words.date(words.now)) (\(words.calendar.timeZone.identifier)): \(Takeoff.printed(estimate.takeoff.name)),"
            + " laid out in \(EstimateNumbers.many(estimate.lines.count, "part"))."
        let shown = accounts.filter { $0.provider == .anthropic }
        guard !shown.isEmpty else {
            return made + " No Claude account to show: none has been added, or every one is hidden in QotaFolio's Settings."
        }
        let newest = readings.compactMap { $0.last { $0.at <= words.now } }
        let theirs = sessionWeek.flatMap { SessionAccounts.account(on: $0, among: accounts + hidden, newest: newest.map(\.reading)) }
        let listed = shown.filter { $0 == theirs } + shown.filter { $0 != theirs }
        let prices = PointPrices.of((accounts + hidden).filter { $0.provider == .anthropic }, in: record, families: ModelFamilies(record))
        let on = Dictionary(uniqueKeysWithValues: listed.map { ($0.id, EstimateOnAccount(estimate, at: prices[$0.id])) })
        // The parts are shown, and numbered, on the first account that has a figure.
        let first = listed.first { !on[$0.id]!.figured.isEmpty }
        let parts = first.map { EstimateParts(on[$0.id]!, name: $0.name) }

        var lines = [made + " Each percent is a share of that limit.", ""]
        for account in listed {
            let last = newest.first { $0.account == account.id }
            let own = readings.first { $0.first?.account == account.id } ?? []
            let now = AccountNow(account, readings: own, asked: askings.first { $0.account == account.id }, words: words)
            lines.append(UsageText.heading(account, last, words: words, isSessions: account == theirs))
            lines += (rows(on[account.id]!, last?.reading, parts, words) + UsageText.troubles(now) + (parts.map { unknown(on[account.id]!, $0) } ?? []))
                .map { "  " + $0 }
            lines.append("")
        }
        if let parts {
            lines += parts.said + [""] + ending(estimate, parts)
        } else {
            lines.append(notKnown(estimate, listed.map { on[$0.id]! }))
        }
        if theirs == nil {
            lines.append("Which account this session runs on is not known.")
        } else if hidden.contains(where: { $0 == theirs }) {
            lines.append("This session runs on an account that is hidden in QotaFolio's Settings.")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - An account

    /// A row for the week, for the own week of each model that has work in the estimate, and for the session's limit.
    private static func rows(_ on: EstimateOnAccount, _ newest: Reading?, _ parts: EstimateParts?, _ words: TimeWords) -> [String] {
        let families = Set(on.estimate.lines.flatMap { ($0.likely ?? [:]).keys })
        let limits = AccountNow.order(newest?.limits ?? []).filter { limit in
            limit.kind == .week || limit.kind == .session || families.contains { $0.isCounted(by: limit.kind) }
        }
        let figured = Set(on.figured), missing = on.estimate.lines.indices.filter { !figured.contains($0) }
        let without = figured.isEmpty ? "" : parts.map { $0.without(missing) } ?? ""
        let rows = limits.map { row($0.kind, on.whole(of: $0.kind), read: $0, without: without, isUnmeasured: !figured.isEmpty, words) }
        return limits.contains { $0.kind == .week } ? rows : [row(.week, on.whole(of: .week), read: nil, without: without, isUnmeasured: false, words)] + rows
    }

    /// "Weekly, takes about 1.4% (0.7 to 2.8%). 95% is left until Fri 13:00, so it fits." With no figure it says what is left
    /// alone. `isUnmeasured`: the work has a figure, and what it is of this limit is not known yet.
    private static func row(
        _ kind: Limit.Kind, _ whole: (likely: Double, range: ClosedRange<Double>)?, read limit: Limit?, without: String, isUnmeasured: Bool, _ words: TimeWords
    ) -> String {
        guard let limit else {
            guard let whole else { return "\(kind.title), what is left has not been read." }
            return "\(kind.title), \(takes(whole))\(without). What is left has not been read."
        }
        let left = LimitLeft(limit, words)
        guard let whole else {
            return "\(kind.title), \(left.said)" + (isUnmeasured ? ", and what the work takes of it is not known yet." : ".")
        }
        let verdict = left.verdict(likely: whole.likely, higher: whole.range.upperBound)
        // A part with no figure can be the largest, so only what is counted can be said to fit.
        let what = without.isEmpty || verdict.hasPrefix("does not") ? "it" : "what is counted"
        return "\(kind.title), \(takes(whole))\(without). \(left.said), so \(what) \(verdict)."
    }

    private static func takes(_ whole: (likely: Double, range: ClosedRange<Double>)) -> String {
        let likely = EstimateNumbers.percent(whole.likely), range = EstimateNumbers.range(whole.range)
        return "takes " + (EstimateNumbers.isUnderTenth(whole.likely) ? "" : "about ") + likely + (range == likely ? "" : " (\(range))")
    }

    /// Why parts have no figure on this account, for those that have their work: too little of a model to say what a point takes.
    private static func unknown(_ on: EstimateOnAccount, _ parts: EstimateParts) -> [String] {
        let lines = on.estimate.lines.indices.filter { !on.unpriced($0).isEmpty }
        guard !lines.isEmpty else { return [] }
        let families = FanOut.Family.allCases.filter { family in lines.contains { on.unpriced($0).contains(family) } }.map(\.name)
        return ["What \(on.figured.isEmpty ? "this work" : parts.called(lines)) takes here is not known yet: too little \(FitText.list(families)) work is on"
            + " record on this account, and the figure comes as Claude Code does more of it here."]
    }

    /// That no account listed has a figure, with what is missing, each said once.
    private static func notKnown(_ estimate: Estimate, _ accounts: [EstimateOnAccount]) -> String {
        var missing: [String] = []
        for case .none(let why) in estimate.lines.map(\.basis) where !missing.contains(why.said) { missing.append(why.said) }
        // A line has no figure anywhere here, so each lacks a model's price on every account.
        let families = FanOut.Family.allCases.filter { family in
            !accounts.isEmpty && accounts.allSatisfy { on in on.estimate.lines.indices.contains { on.unpriced($0).contains(family) } }
        }
        if !families.isEmpty { missing.append("no account above has enough \(FitText.list(families.map(\.name))) work on record") }
        return "What this work takes is not known yet: \(FitText.list(missing)), and the record fills as Claude Code works."
    }

    // MARK: - What it stands on

    private static func ending(_ estimate: Estimate, _ parts: EstimateParts) -> [String] {
        let agents = estimate.takeoff.lines.compactMap(\.agents)
        let isOpen = agents.contains { $0.count.lowest < $0.count.highest }
        let isSonnet = estimate.lines.contains { $0.likely?[.sonnet] != nil }
        return [parts.movers, notCounted(estimate), parts.standsOn,
                "A usual agent is the mean of your latest at that model and effort, whatever work they were given."
                    + (estimate.takeoff.isHeadCount ? " Nothing of the work was read." : ""),
                "The range is from half to twice the likely figure" + (isOpen ? ", and wider where a number is not known yet" : "")
                    + ". That width is fixed, and not learned from your own estimates yet."
                    + (parts.hasOwnWork ? " For work that a session does itself, a range like this is not tested." : ""),
                "Percents are at the rate each account has lately counted such work." + (isSonnet ? " " + FitText.sonnetRate : "")]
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
            let more = not.unnamed.count - mostFiles
            let named = not.unnamed.prefix(mostFiles).map { Takeoff.printed($0) } + (more > 0 ? ["\(more) more"] : [])
            items.append("\(EstimateNumbers.many(not.unnamed.count, "file")) of the source that no part names (\(FitText.list(named)))")
        }
        if let nested = not.nested, nested >= 0.05 {
            items.append("agents that these agents launch themselves, which came to \(Whole.points(100 * nested))% of your past agents' own work")
        }
        items.append("any use of the account outside this work")
        return "Not counted: " + (items.count == 1 ? items[0] : items.dropLast().joined(separator: ", ") + ", and " + items.last!) + "."
    }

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
        case .noSession: "which session asks is not known"
        case .tooFewTurns: "fewer than five turns of your sessions are on record"
        case .tooFewAgents: "fewer than five agents are on record that say how a job goes"
        }
    }
}
