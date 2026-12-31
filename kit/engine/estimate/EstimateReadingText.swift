import Foundation

/// A kept estimate as it stands when it is asked for again: while its work runs a reading, with what is left of the work held against
/// what is left of each limit, and when the work has ended an account, which `EstimateAccountText` says.
///
/// Every percent is at today's prices, of what was said as of what was taken. It gives no judgement of the work and tells the
/// reader to do nothing. What an account says of itself is in the words of `EstimateText`.
public enum EstimateReadingText {
    /// What the runs until now say of an estimate that a loop asked for.
    ///
    /// - `layout`: the one that the estimate was made from, when the caller has it. Without it a part goes by its number.
    /// - `runs` and `record`: from thirty days before the estimate until now.
    /// - `ended`: this person's earlier estimates whose work has ended. Empty when none is kept.
    /// - `overAt`: when the caller said that the work was over. Nil when he did not, and then the runs say it.
    public static func text(
        _ kept: KeptEstimate, by loop: String, layout: Takeoff?, runs: [Run], record: WorkRecord, ended: [EndedEstimate], overAt: Date?, on accounts: EstimateAccounts
    ) -> String {
        let now = accounts.words.now, pieces = WorkPieces(runs, record.runs, at: now)
        return text(AskedAgain(EstimateWork(kept, by: loop, among: pieces, overAt: overAt), among: pieces), layout: layout, on: accounts) {
            Estimator(NamedFiles([:]), nil, runs, record, ended, at: now).learned
        }
    }

    /// What a settled estimate says: the account of what its work took when that was last worked out.
    public static func text(_ row: EstimateRow, layout: Takeoff?, on accounts: EstimateAccounts) -> String {
        text(AskedAgain(row.said, row.took, isSaidOver: row.overAt != nil), layout: layout, on: accounts) { preconditionFailure("a settled estimate is no reading") }
    }

    /// - `learned`: what a layout gets today, asked for when the work runs.
    static func text(_ again: AskedAgain, layout: Takeoff?, on accounts: EstimateAccounts, _ learned: () -> Learned) -> String {
        let now = accounts.words.now, kept = again.kept
        let made = "of \(accounts.moment(kept.at)), "
        if let none = accounts.none { return "QotaFolio's estimate \(made)as it stands at \(accounts.time(now, after: kept.at)). \(none)" }

        /// The first listed account on which some line, or something that ran, has a figure.
        func shown(_ isFigured: (ShareOfAccount) -> Bool) -> Account { accounts.listed.first { isFigured(accounts.share($0)) } ?? accounts.listed[0] }
        let account = shown { share in
            kept.lines.contains { $0.likely.map { share.unpriced($0).isEmpty } ?? false } || again.account.lines.contains { line in line.took.map { took in took.contains { share.unpriced([$0.key: $0.value]).isEmpty } } ?? false }
        }
        let words = KeptWords(kept, layout, on: accounts.share(account))
        let lines = again.isAccount ? EstimateAccountText.lines(again, words, on: account, accounts, made: "QotaFolio's account of the estimate \(made)")
            : reading(EstimateReading(again.work!, learned()), again.account, words, on: account, accounts, made: made)
        let another = words.isAnother ? ["The layout handed in is not the one that this estimate was made from, so its parts go by number."] : []
        return (lines + again.others(accounts) + another + [accounts.whose].compactMap(\.self)).joined(separator: "\n")
    }

    private static func reading(_ reading: EstimateReading, _ took: EstimateAccount, _ words: KeptWords, on shown: Account, _ accounts: EstimateAccounts, made: String) -> [String] {
        let work = reading.work, on = accounts.listed.map { (account: $0, on: ReadingOnAccount(reading: reading, share: accounts.share($0))) }
        let head = "QotaFolio's estimate \(made)as it stands at \(accounts.time(accounts.words.now, after: work.kept.at))" + (words.name.map { ": \($0)." } ?? ".")
        var lines = [head + " " + count(work), ""]
        let families = Set(work.kept.lines.flatMap { ($0.likely ?? [:]).keys }).union(reading.lines.flatMap { ($0.total ?? [:]).keys })
        for (account, one) in on {
            let missing = one.missing, isFigured = missing.count < reading.lines.count
            lines.append(accounts.heading(account))
            lines += (accounts.limits(account, of: families).map { kind, read in
                let left = one.whole(of: kind).map { ($0.likely - $0.spent, $0.range.lowerBound - $0.spent...$0.range.upperBound - $0.spent) }
                return EstimateText.row(kind, left, read: read, without: isFigured && !missing.isEmpty ? " without " + words.numbered(missing) : "",
                                        isUnmeasured: isFigured, accounts.words, work: "what is left of it ")
            } + accounts.troubles(account) + unknown(one, words, missing, isFigured: isFigured)).map { "  " + $0 }
            lines.append("")
        }
        let said = ReadingParts(on: on.first { $0.account == shown }!.on, took: took, words: words, accounts: accounts, name: shown.name)
        return lines + said.lines + [""] + said.notes + EstimateRange(reading).said + [EstimateText.rate(isSonnet: families.contains(.sonnet))]
    }

    /// "3 of 7 agents have ended, and 1 runs."
    private static func count(_ work: EstimateWork) -> String {
        let places = work.kept.lines.indices.filter { work.kept.lines[$0].agents.map { $0.again == nil } ?? false }
        guard !places.isEmpty else { return "None of its parts is work of agents, so nothing says yet how far it is." }
        let low = places.reduce(0) { $0 + work.ran($1) + work.toCome($1).lowerBound }, high = places.reduce(0) { $0 + work.ran($1) + work.toCome($1).upperBound }
        let ended = places.reduce(0) { $0 + work.ended($1) }
        let running = Set((work.ofLine.joined() + work.inNoPart + work.nested + work.older).filter { $0.state == .runs }.map(\.agent)).count
        if high == 1 {
            let isRunning = places.contains { work.ofLine[$0].contains { $0.state == .runs } }
            return "Its one agent \(ended == 1 ? "has ended" : isRunning ? "runs" : "has not ended")."
        }
        let agents = "\(low == high ? "\(low)" : "\(low) to \(high)") agents"
        return "\(ended == 0 ? "None" : "\(ended)") of \(agents) \(ended > 1 ? "have" : "has") ended, and \(running == 0 ? "none runs" : running == 1 ? "1 runs" : "\(running) run")."
    }

    private static func unknown(_ on: ReadingOnAccount, _ words: KeptWords, _ missing: [Int], isFigured: Bool) -> [String] {
        let unpriced = missing.filter { !on.share.unpriced(on.reading.lines[$0].total ?? [:]).isEmpty }
        guard !unpriced.isEmpty else { return [] }
        let families = FanOut.Family.allCases.filter { family in unpriced.contains { on.share.unpriced(on.reading.lines[$0].total!).contains(family) } }
        return [EstimateText.unknown(isFigured ? words.numbered(unpriced) : "this work", families)]
    }
}

/// The parts of a reading on one account's week, each with what it now comes to beside what was estimated.
private struct ReadingParts {
    let on: ReadingOnAccount
    /// What the work took so far.
    let took: EstimateAccount
    let words: KeptWords
    let accounts: EstimateAccounts
    let name: String

    private var work: EstimateWork { on.reading.work }
    private func ofWeek(_ work: EstimateReading.Work?) -> Double? { work.flatMap { $0.isEmpty ? 0 : on.share.percent($0, of: .week) } }

    var lines: [String] {
        let estimated = work.kept.lines.compactMap { ofWeek($0.likely) }
        var said = ["Where it stands, on \(name)'s week: "]
        if let whole = on.whole(of: .week) {
            let missing = on.missing
            said[0] += "\(EstimateNumbers.about(whole.likely)) in all" + (EstimateNumbers.range(whole.range) == EstimateNumbers.percent(whole.likely) ? "" : " (\(EstimateNumbers.range(whole.range)))")
                + (missing.isEmpty ? "" : " without \(words.numbered(missing))") + (estimated.isEmpty ? "" : ", where \(EstimateNumbers.percent(estimated.reduce(0, +))) was estimated")
                + ". Its agents have taken \(whole.spent > 0 ? EstimateNumbers.percent(whole.spent) : "nothing") so far."
        } else {
            said[0] += "not known."
        }
        for place in words.order {
            let (figure, detail) = part(on.reading.lines[place])
            said.append("  \(words.number(place)). \(words.label(place)): \(figure)")
            if !detail.isEmpty { said.append("     " + detail) }
        }
        if let unplanned { said.append("  \(words.order.count + 1). In no part: \(unplanned)") }
        return said
    }

    private func part(_ line: EstimateReading.Line) -> (figure: String, detail: String) {
        let said = work.kept.lines[line.place], estimated = ofWeek(said.likely), total = ofWeek(line.total)
        guard let total else {
            let unpriced = on.share.unpriced(line.total ?? [:])
            return (unpriced.isEmpty ? "not known, as when it was estimated." : "not known. Too little \(FitText.list(unpriced.map(\.name))) work is on record on this account.", detail(line).joined(separator: " "))
        }
        switch said.who {
        case .ownTurns: return ("\(EstimateNumbers.percent(total)), as estimated. They are counted when the work has ended.", "")
        case .ownWork: return ("\(EstimateNumbers.percent(total)), as estimated: what this session has done so far is not told apart.", "")
        case .agents, .askedLater:
            let figure = estimated.map { abs($0 - total) < 1e-9 ? ", as estimated." : ", where \(EstimateNumbers.percent($0)) was estimated." } ?? ", and no figure was estimated."
            return (EstimateNumbers.percent(total) + figure, detail(line).joined(separator: " "))
        }
    }

    private func one(_ units: Double, _ line: EstimateReading.Line) -> String {
        let family = work.kept.lines[line.place].agents?.family ?? work.ofLine[line.place].first?.family
        return family.flatMap { on.share.percent([$0: units], of: .week) }.map(EstimateNumbers.one) ?? "an amount not known here"
    }

    /// What has ended and took, and what is taken from that.
    private func detail(_ line: EstimateReading.Line) -> [String] {
        let pieces = work.ofLine[line.place], said = work.kept.lines[line.place]
        guard said.agents != nil else { return pieces.isEmpty ? [] : ["\(EstimateNumbers.many(pieces.count, "message")) took \(EstimateNumbers.percent(ofWeek(line.spent) ?? 0)) so far."] }
        var details: [String] = []
        if line.ended > 0 {
            let before = said.one?.values.reduce(0, +)
            details.append("\(line.ended) \(line.ended == 1 ? "has" : "have") ended and took \(one(line.took / Double(line.ended), line))\(line.ended == 1 ? "" : " each")"
                + (before.map { ", where \(one($0, line)) was said" } ?? "") + ".")
            let low = line.toCome.lowerBound, high = line.toCome.upperBound
            let rest = [line.running == 0 ? nil : line.running == 1 ? "the one that runs" : "the \(line.running) that run",
                        high == 0 ? nil : low == high ? high == 1 ? "the one to come" : "the \(high) to come" : low == 0 ? high == 1 ? "the one that may still come" : "up to \(high) that may still come" : "the \(low) to \(high) to come"].compactMap(\.self)
            if !rest.isEmpty {
                let isOne = rest.count == 1 && (line.running == 1 || high == 1)
                let what = FitText.list(rest)
                details.append(what.prefix(1).uppercased() + what.dropFirst() + " \(isOne ? "is" : "are") taken from \(line.ended == 1 ? "that one" : "those").")
            }
        } else if line.running > 0 {
            let taken = pieces.filter { $0.state == .runs }.reduce(0) { $0 + $1.units }
            details.append("\(line.running) \(line.running == 1 ? "runs and has" : "run and have") taken \(one(taken, line))\(line.running == 1 ? "" : " together") so far.")
        }
        return details + words.unusual(took.lines[line.place])
    }

    /// What ran and no part has, with what it took.
    private var unplanned: String? {
        let who = words.unplanned(took, isBeside: true)
        guard !who.isEmpty else { return nil }
        let took = EstimateWork.took(work.inNoPart + work.nested + work.older), unpriced = on.share.unpriced(took)
        return (unpriced.isEmpty ? EstimateNumbers.percent(ofWeek(took) ?? 0) : "not known, with too little \(FitText.list(unpriced.map(\.name))) work on record on this account")
            + ". \(who), which the estimate did not count."
    }

    /// What a reader of the parts has to know of all of them.
    var notes: [String] {
        var said: [String] = []
        let waiting = on.reading.lines.filter { work.kept.lines[$0.place].agents != nil && $0.ended == 0 && $0.running + $0.toCome.upperBound > 0 && on.isFigured($0) }
        if !waiting.isEmpty { said.append("A part where no agent has ended stands as it was estimated.") }
        said += words.alike(took) { words.numbered($0) }
        if let since = work.quietSince, !work.short.isEmpty {
            let isAny = !work.ofLine.joined().isEmpty || !work.inNoPart.isEmpty
            said.append("\(isAny ? "Nothing has run since \(accounts.time(since, after: accounts.words.now))" : "None of its agents has begun"), and \(words.numbered(work.short)) \(work.short.count == 1 ? "is" : "are") still to come.")
        }
        return said + words.other(took, accounts)
    }
}

extension KeptWords {
    /// What of a part's pieces is counted otherwise than as an agent that ended.
    func unusual(_ line: EstimateAccount.Line) -> [String] {
        let (stopped, unheard, inPart) = (line.stopped, line.unheard, line.inPart)
        var said: [String] = []
        if stopped > 0 { said.append("\(stopped) \(stopped == 1 ? "was" : "were") stopped or failed, and what \(stopped == 1 ? "it" : "they") took is counted here.") }
        if unheard > 0 { said.append("The end of \(unheard) was not heard, so \(unheard == 1 ? "it is" : "they are") counted as far as \(unheard == 1 ? "it was" : "they were") heard.") }
        if inPart > 0 { said.append("\(inPart == 1 ? "One" : "\(inPart)") of them \(inPart == 1 ? "was" : "were") heard only in part, so \(inPart == 1 ? "it" : "they") took more than is counted here.") }
        return said
    }

    /// Who ran and is in no part: what the loop launched, and with `isBeside` what its agents launched and what older ones were asked.
    func unplanned(_ took: EstimateAccount, isBeside: Bool) -> String {
        let launched = took.inNoPart, nested = took.nested, older = took.older
        var said = [launched.who.isEmpty ? nil : Self.who(launched.who), launched.messages == 0 ? nil : Self.messages(launched.messages) + " to agents of the work"]
        if isBeside {
            said += [nested.who.isEmpty ? nil : Self.who(nested.who) + (nested.who.reduce(0) { $0 + $1.agents } == 1 ? " that an agent launched" : " that agents launched"),
                     nested.messages == 0 ? nil : Self.messages(nested.messages) + " to agents that agents launched",
                     older.isEmpty ? nil : Self.messages(older.messages) + " to agents from before the estimate"]
        }
        return FitText.list(said.compactMap(\.self))
    }

    func alike(_ took: EstimateAccount, _ called: ([Int]) -> String) -> [String] {
        took.alike.map { places in
            let parts = called(places)
            return parts.prefix(1).uppercased() + parts.dropFirst() + " are alike in model, effort and type, so which agent was of which is taken from the order they began."
        }
    }

    /// "2 Opus agents at high began from 14:10 on, after an hour in which nothing of it ran, and no part was short of them. They are taken as other work."
    func other(_ took: EstimateAccount, _ accounts: EstimateAccounts) -> [String] {
        guard let other = took.other else { return [] }
        let isOne = other.who.reduce(0) { $0 + $1.agents } == 1
        return ["\(Self.who(other.who)) began \(isOne ? "at" : "from") \(accounts.time(other.from, after: accounts.words.now))\(isOne ? "" : " on"), after an hour in which nothing of it ran, and no part was short of"
            + " \(isOne ? "it. It is" : "them. They are") taken as other work."]
    }
}
