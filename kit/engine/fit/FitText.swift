import Foundation

/// What `qota usage` prints when it is given a launch: for each visible Claude account, the share of each limit that
/// the launch is likely to take, what is left of that limit, and whether the launch fits, then where the figures come
/// from. Claude reads it cold, and weighs its plan with it.
///
/// It is a projection and no rule. It says a likely figure first and never a warning, tells Claude nothing to do, and
/// says percents of the person's limits and never dollars. It says how many agents each figure stands on, so a
/// reader can judge how far to trust it.
///
/// The session's account comes first, then the panel's order. An account's heading, its age and its troubles are
/// `UsageText`'s own.
public enum FitText {
    /// The last line whenever a figure is given: how to use one.
    static let howToUse = "This is a projection to plan with, and not a rule."
        + " The shares show where a better-fitting model, effort or brief would do the same work on less,"
        + " and a second call with that launch compares the two."

    /// - `accounts`: the ones the person sees, in the panel's order. `hidden` ones are not listed, and their work counts.
    /// - `readings`: each account's, for what is left now. The record's own are for what a percent has lately taken.
    public static func text(
        _ launch: FanOut, _ accounts: [Account], hidden: [Account], readings: [[SentReading]], askings: [Asking],
        record: WorkRecord, words: TimeWords, sessionWeek: SessionWeek?
    ) -> String {
        let made = "QotaFolio's projection at \(words.date(words.now)) (\(words.calendar.timeZone.identifier)) for \(said(launch))."
        let shown = accounts.filter { $0.provider == .anthropic }
        guard !shown.isEmpty else {
            return made + " No Claude account to show: none has been added, or every one is hidden in QotaFolio's Settings."
        }
        let newest = readings.compactMap { $0.last { $0.at <= words.now } }
        let theirs = sessionWeek.flatMap { SessionAccounts.account(on: $0, among: accounts + hidden, newest: newest.map(\.reading)) }
        let listed = shown.filter { $0 == theirs } + shown.filter { $0 != theirs }
        let projection = Projection(of: launch, for: (accounts + hidden).filter { $0.provider == .anthropic }, from: record)

        var lines = [made + " Each percent is a share of that limit.", ""]
        for account in listed {
            let last = newest.first { $0.account == account.id }
            let own = readings.first { $0.first?.account == account.id } ?? []
            let now = AccountNow(account, readings: own, asked: askings.first { $0.account == account.id }, words: words)
            lines.append(UsageText.heading(account, last, words: words, isSessions: account == theirs))
            lines += (rows(launch, projection, account.id, last?.reading, words) + UsageText.troubles(now)
                      + borrowed(projection, on: account.id) + assumed(projection, on: account.id)
                      + newRate(projection, on: account.id, words)).map { "  " + $0 }
            lines.append("")
        }
        if projection.parts.isEmpty {
            lines.append(notKnown(projection.leftOut))
        } else {
            lines += shares(projection, on: listed[0]) + projection.leftOut.map(leftOut)
                + [source(projection.parts, besideSession: listed.contains { showsSession($0, newest) })]
        }
        if theirs == nil {
            lines.append("Which account this session runs on is not known.")
        } else if hidden.contains(where: { $0 == theirs }) {
            lines.append("This session runs on an account that is hidden in QotaFolio's Settings.")
        }
        if !projection.parts.isEmpty { lines.append(howToUse) }
        return lines.joined(separator: "\n")
    }

    // MARK: - An account

    /// A row for the week, for the own limit of each model that the launch names, and for the session.
    private static func rows(_ launch: FanOut, _ projection: Projection, _ account: AccountID, _ newest: Reading?, _ words: TimeWords) -> [String] {
        let limits = AccountNow.order(newest?.limits ?? []).filter { limit in
            limit.kind == .week || limit.kind == .session || launch.groups.contains { $0.family.isCounted(by: limit.kind) }
        }
        let week = projection.takes(of: .week, on: account)
        let rows = limits.map { limit in
            let takes = projection.takes(of: limit.kind, on: account)
            return row(limit.kind, takes: takes, read: limit, words, isUnmeasured: limit.kind == .session && takes == nil && week != nil)
        }
        return limits.contains { $0.kind == .week } ? rows : [row(.week, takes: week, read: nil, words)] + rows
    }

    /// "Weekly, takes about 1%, rarely more than 4%. 91% is left until Fri 13:00, so it fits." With no figure it says
    /// what is left alone. `isUnmeasured`: the launch has a figure, and what it is of this limit is not known yet.
    private static func row(_ kind: Limit.Kind, takes likely: Double?, read limit: Limit?, _ words: TimeWords, isUnmeasured: Bool = false) -> String {
        guard let limit else {
            guard let likely else { return "\(kind.title), what is left has not been read." }
            return "\(kind.title), \(takes(likely)). What is left has not been read."
        }
        let reset = limit.resets.map { words.now >= $0.instant } ?? false
        let used = reset ? 0 : limit.used.value
        let left = "\(Whole.left(used))% is left" + (limit.resets.map { (reset ? " since it reset " : " until ") + words.day($0.instant) } ?? "")
        guard let likely else {
            return "\(kind.title), \(left)" + (isUnmeasured ? ", and what the launch takes of it is not known yet." : ".")
        }

        let fits = if used + likely * Projection.higher <= 100 {
            "fits"
        } else if used + likely <= 100 {
            "likely fits"
        } else if limit.resets == nil || reset || likely > 100 {
            // A launch that takes more than the whole limit does not fit after the reset either.
            "does not fit"
        } else {
            "does not fit before then"
        }
        return "\(kind.title), \(takes(likely)). \(left), so it \(fits)."
    }

    private static func takes(_ likely: Double) -> String {
        let higher = likely * Projection.higher
        if isUnderOne(higher) { return "takes under 1%, and rarely more" }
        return "takes \(isUnderOne(likely) ? "" : "about ")\(percent(likely)), rarely more than \(percent(higher))"
    }

    /// That the account's figures, or some of them, stand on another account's price.
    private static func borrowed(_ projection: Projection, on account: AccountID) -> [String] {
        let borrowed = Set(projection.borrowed(on: account).map(\.group.family))
        guard !borrowed.isEmpty else { return [] }
        guard projection.hasPrice(account) else {
            return ["Little work is on record on this account yet, so its figures use the highest rate among the others."]
        }
        let families = list(FanOut.Family.allCases.filter(borrowed.contains).map(\.name))
        return ["Little \(families) work is on record on this account yet, so the figures for \(families) use the highest rate among the others."]
    }

    /// That the figures of a model stand on a price assumed from the account's price of other work. There may be plenty of
    /// the model's work, always in one proportion to the other's or from before a step. Families named together share a rate.
    private static func assumed(_ projection: Projection, on account: AccountID) -> [String] {
        let assumed = Set(projection.assumed(on: account).map(\.group.family))
        guard !assumed.isEmpty else { return [] }
        let families = list(FanOut.Family.allCases.filter(assumed.contains).map(\.name))
        let other = (assumed.contains(.sonnet) ? FanOut.Family.opus : .sonnet).name
        return ["This account's record cannot yet tell \(families)'s rate from \(other)'s,"
            + " so the figures for \(families) use a rate assumed from the account's rate for \(other)."]
    }

    /// That the account's figures stand on little work, because it has only lately begun to count at the rate they use.
    private static func newRate(_ projection: Projection, on account: AccountID, _ words: TimeWords) -> [String] {
        projection.newRate(on: account).map {
            ["This account has counted work at a new rate since \(words.day($0)), and its figures use that rate."]
        } ?? []
    }

    // MARK: - The launch

    /// "6 Opus agents at high, 60 minutes each", or several groups as a list.
    private static func said(_ launch: FanOut) -> String {
        list(launch.groups.map { group in
            agents(group) + (group.minutes.map { ", " + minutes(Double($0)) + (group.count == 1 ? "" : " each") } ?? "")
        })
    }

    private static func agents(_ group: FanOut.Group) -> String {
        "\(group.count) \(group.family.name) \(group.count == 1 ? "agent" : "agents") at \(group.effort.rawValue)"
    }

    /// Each group's share of the launch on one account, when there are several. Another account's prices give other shares.
    private static func shares(_ projection: Projection, on account: Account) -> [String] {
        guard projection.parts.count > 1 else { return [] }
        let points = projection.parts.map { projection.points($0, on: account.id) }
        let whole = points.reduce(0, +)
        let said = zip(projection.parts, points).enumerated().map { i, part in
            agents(part.0.group) + (i > 0 ? " " : part.0.group.count == 1 ? " is " : " are ") + percent(100 * part.1 / whole)
        }
        return ["Of what the launch takes of \(account.name)'s week, \(list(said)).", ""]
    }

    /// "1 Haiku agent at low is not in these figures: fewer than five Haiku agents are on record."
    private static func leftOut(_ group: FanOut.Group, _ missing: Projection.Missing) -> String {
        "\(agents(group)) \(group.count == 1 ? "is" : "are") not in these figures: \(why(group, missing))."
    }

    /// That no group has a figure, with what is missing, each said once.
    private static func notKnown(_ leftOut: [(group: FanOut.Group, why: Projection.Missing)]) -> String {
        var missing: [String] = []
        for one in leftOut.map({ why($0.group, $0.why) }) where !missing.contains(one) { missing.append(one) }
        return "What this launch takes is not known yet: \(list(missing)), and the record fills as Claude Code works."
    }

    private static func why(_ group: FanOut.Group, _ missing: Projection.Missing) -> String {
        switch missing {
        case .agents: "fewer than five \(group.family.name) agents\(longEnough(group)) are on record"
        case .price: "too little \(group.family.name) work is on record to say what it takes of an account"
        }
    }

    /// Where the figures come from, so that a reader can judge them. Beside a Session row it says what that limit is,
    /// because the text says "session" of Claude Code's own too, and why another account has no such row.
    private static func source(_ parts: [Projection.Part], besideSession: Bool) -> String {
        var stands: [String] = []
        for (group, agent) in parts.map({ ($0.group, $0.agent) }) {
            let one = "the latest \(agent.agents) \(group.family.name) agents at \(agent.anyEffort ? "any effort" : group.effort.rawValue)"
                + (group.minutes == nil ? " (\(about(agent.minutes)) each)" : longEnough(group))
                + (agent.anyEffort ? ", as fewer than five at \(group.effort.rawValue) \(group.minutes == nil ? "are on record" : "ran that long")" : "")
            if !stands.contains(one) { stands.append(one) }
        }
        return "The figures come from this person's own record of work: the \(stands.count == 1 ? "average" : "averages") of \(list(stands)),"
            + " at the rate each account has lately counted such work."
            + " Where an account is also used outside Claude Code on this Mac, such as in chat, the figures run high."
            + " The higher figure is three times the likely one."
            + " This session's own turns come on top."
            + (besideSession ? " A Session row is the provider's short limit of a few hours, and an account without one reports no such limit." : "")
    }

    private static func showsSession(_ account: Account, _ newest: [SentReading]) -> Bool {
        newest.first { $0.account == account.id }?.reading.limit(.session) != nil
    }

    private static func longEnough(_ group: FanOut.Group) -> String {
        group.minutes == nil ? "" : " that ran \(minutes(group.shortest)) or more"
    }

    // MARK: - Numbers and lists

    /// Below this a percent rounds to none, or to a one that it does not reach.
    private static func isUnderOne(_ percent: Double) -> Bool { percent < 0.95 }

    private static func percent(_ value: Double) -> String { isUnderOne(value) ? "under 1%" : "\(Whole.points(value))%" }

    /// "60 minutes", "1 minute", "2.5 minutes".
    private static func minutes(_ value: Double) -> String {
        let number = value == value.rounded() ? "\(Int(value))" : "\(value)"
        return "\(number) \(value == 1 ? "minute" : "minutes")"
    }

    private static func about(_ minutes: Double) -> String {
        minutes < 0.5 ? "under 1 min" : "about \(Whole.points(minutes)) min"
    }

    /// "a", "a and b", "a, b and c". A comma stands before the "and" too when an item before it holds one.
    private static func list(_ items: [String]) -> String {
        guard let last = items.last, items.count > 1 else { return items.joined() }
        let first = items.dropLast()
        return first.joined(separator: ", ") + (first.contains { $0.contains(",") } ? ", and " : " and ") + last
    }
}

private extension FanOut.Family {
    /// "Opus".
    var name: String { rawValue.capitalized }
}
