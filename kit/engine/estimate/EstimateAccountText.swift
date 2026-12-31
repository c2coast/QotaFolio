import Foundation

/// The account of an estimate whose work has ended: what the work took beside what was said, and whether that is inside the range. It is
/// printed from the estimate and from `EstimateAccount` alone, so one of last year reads as one of today.
///
/// What the loop launched and no part has is judged with the parts, because leaving it out of the layout is the estimate's own
/// error, and the range was learned from works that hold every agent their session launched. What agents launched themselves is
/// named beside. A part that never ran is an error of the layout too, so what was said of it stays, and its row says that none ran. A part
/// that nothing can say is taken out of both sides. `HeldEstimate` says which is which, for this text as for the next estimates.
enum EstimateAccountText {
    typealias Work = EstimateAccount.Work

    static func lines(_ again: AskedAgain, _ words: KeptWords, on account: Account, _ accounts: EstimateAccounts, made: String) -> [String] {
        let took = again.account
        let held = Held(kept: again.kept, account: took, words: words, share: accounts.share(account), name: account.name)
        var lines = [made + "at \(accounts.time(accounts.words.now, after: again.kept.at))" + (words.name.map { ": \($0)." } ?? "."), ""] + held.judged + [""] + EstimateTable.said(held.table)
        var notes = running(took.running, isFinal: again.isSettled)
        for place in words.order { notes += words.unusual(took.lines[place]).map { "Of \(words.called([place])): " + EstimateText.opened($0) } }
        notes += words.alike(took, words.called) + words.other(took, accounts) + again.word(accounts)
        if !notes.isEmpty { lines += [""] + notes }
        return lines
    }

    /// An account that is worked out no more says what still ran when it was.
    private static func running(_ count: Int, isFinal: Bool) -> [String] {
        guard count > 0 else { return [] }
        let isOne = count == 1, ran = isFinal ? "still ran when this was last worked out" : isOne ? "still runs" : "still run"
        return ["\(EstimateNumbers.many(count, "agent")) \(ran), and \(isOne ? "is counted as far as it was" : "are counted as far as they were") heard."]
    }

    /// The table of one account and the sentences over it.
    private struct Held {
        let kept: KeptEstimate, account: EstimateAccount, words: KeptWords
        let share: ShareOfAccount
        let name: String

        private func ofWeek(_ work: Work) -> Double? { work.isEmpty ? 0 : share.percent(work, of: .week) }

        /// Why a part is on neither side of the judgement. One whose work has no price on this account has no figure here.
        private func out(_ place: Int) -> HeldEstimate.Out? {
            if case .failure(let why) = HeldEstimate(kept: kept, account: account).part(place) { return why }
            return estimated(place) == nil || took(place) == nil ? .noFigure : nil
        }

        private func estimated(_ place: Int) -> Double? { kept.lines[place].likely.flatMap(ofWeek) }

        private func took(_ place: Int) -> Double? { account.lines[place].took.flatMap(ofWeek) }

        // MARK: - The judgement

        var judged: [String] {
            let places = words.order.filter { out($0) == nil }, unplanned = ofWeek(account.inNoPart.took)
            let without = words.order.filter { out($0) != nil }
            guard account.endedAt != nil else { return ["No agent was launched for this estimate."] + beside }
            guard !places.isEmpty else { return ["Nothing of this estimate can be held against what was taken, without \(reasons(without))."] + beside }
            let took = places.reduce(0) { $0 + self.took($1)! } + (unplanned ?? 0), estimated = places.reduce(0) { $0 + self.estimated($1)! }
            let range = estimated * kept.ends.lowerBound...estimated * kept.ends.upperBound
            let ended = took < range.lowerBound - 1e-9 ? "below its range" : took > range.upperBound + 1e-9 ? "above its range" : "inside its range"
            let less = without.isEmpty ? "The" : "Without \(without.count == 1 && (words.lines == nil || kept.lines[without[0]].who != .ownTurns) ? "it" : "them") the"
            return ["On \(name)'s week it took \(EstimateNumbers.percent(took))\(without.isEmpty ? "" : " without \(reasons(without))"). "
                + "\(less) estimate was \(EstimateNumbers.about(estimated, range)), so it ended \(ended)."
                + (unplanned == nil ? " What ran in no part is not in that, because too little work of its model is on record on this account." : "")] + beside
        }

        private func reasons(_ places: [Int]) -> String {
            HeldEstimate.Out.allCases.compactMap { reason in
                let these = places.filter { out($0) == reason }
                guard !these.isEmpty else { return nil }
                let why = switch reason {
                case .noFigure: these.count == 1 ? "has no figure" : "have no figure"
                case .notApart: "this session did itself among its other turns"
                case .notKnown: words.lines == nil && these.count == 1 ? "is not known" : "are not known"
                }
                return words.called(these) + ", which " + why
            }.joined(separator: ", and without ")
        }

        /// "Beside it, agents that these agents launched took 0.2%, which the estimate did not count."
        private var beside: [String] {
            func took(_ beside: EstimateAccount.Beside, _ who: String) -> String? {
                beside.isEmpty ? nil : "\(who) took \(ofWeek(beside.took).map(EstimateNumbers.percent) ?? "an amount not known here")"
            }
            let said = [took(account.nested, "agents that these agents launched"), took(account.older, "messages to agents from before the estimate")].compactMap(\.self)
            return said.isEmpty ? [] : ["Beside it, \(FitText.list(said)), which the estimate did not count."]
        }

        // MARK: - The table

        var table: [[String]] {
            var rows = [["", "estimated", "took"]]
            for place in words.order {
                let label = words.label(place)
                rows.append([words.lines == nil ? "Part \(words.number(place)), \(EstimateText.opened(label))" : label, estimated(place).map(EstimateNumbers.percent) ?? "not known",
                             cell(place), note(place)])
            }
            if !account.inNoPart.isEmpty {
                rows.append(["In no part", "none", ofWeek(account.inNoPart.took).map(EstimateNumbers.percent) ?? "not known", words.unplanned(account, isBeside: false)])
            }
            return rows
        }

        private func cell(_ place: Int) -> String {
            if kept.lines[place].who == .ownWork { return "not told apart" }
            if account.lines[place].took?.isEmpty ?? false { return "none" }
            return took(place).map(EstimateNumbers.percent) ?? "not known"
        }

        private func note(_ place: Int) -> String {
            let line = account.lines[place], said = kept.lines[place], ran = line.ran == 0 ? "none" : "\(line.ran)"
            switch said.who {
            case .ownWork: return ""
            case .ownTurns:
                guard let requests = line.requests else { return "" }
                return EstimateNumbers.many(requests, "request") + (said.requests.map { ", where about \(Whole.points($0)) \(Whole.points($0) == 1 ? "was" : "were") estimated" } ?? "")
            case .askedLater: return line.messages == 0 ? "" : KeptWords.messages(line.messages)
            case .agents(let agents):
                if line.ran < agents.lowest { return "\(ran) of \(agents.lowest == agents.highest ? "\(agents.lowest)" : "at least \(agents.lowest)") ran" }
                return agents.lowest < agents.highest ? "\(ran) ran" : ""
            }
        }
    }
}
