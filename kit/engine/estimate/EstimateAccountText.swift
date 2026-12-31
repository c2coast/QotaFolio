import Foundation

/// The account of an estimate whose work has ended: what the work took beside what was said, and whether that is inside the range.
///
/// What the loop launched and no part has is judged with the parts, because leaving it out of the layout is the estimate's own
/// error, and the range was learned from works that hold every agent their session launched. What agents launched themselves is
/// named beside. A part that never ran is an error of the layout too, so what was said of it stays, and its row says that none ran. A part
/// that nothing can say is taken out of both sides. `HeldEstimate` says which is which, for this text as for the next estimates.
enum EstimateAccountText {
    typealias Work = EstimateReading.Work

    static func lines(_ work: EstimateWork, _ words: KeptWords, among pieces: WorkPieces, on account: Account, _ accounts: EstimateAccounts, made: String) -> [String] {
        let held = Held(held: HeldEstimate(work: work, turns: OwnTurns(work, pieces)), words: words, share: accounts.share(account), name: account.name)
        var lines = [made + "at \(accounts.time(accounts.words.now, after: work.kept.at))" + (words.name.map { ": \($0)." } ?? "."), ""] + held.judged + [""] + EstimateTable.said(held.table)
        let running = Set((work.ofLine.joined() + work.inNoPart + work.nested + work.older).filter { $0.state == .runs }.map(\.agent)).count
        var notes = running == 0 ? [] : ["\(EstimateNumbers.many(running, "agent")) still \(running == 1 ? "runs, and is counted as far as it was" : "run, and are counted as far as they were") heard."]
        for place in words.order { notes += words.unusual(work.ofLine[place]).map { "Of \(words.called([place])): " + EstimateText.opened($0) } }
        notes += words.alike(work, words.called) + words.other(work, accounts)
        if !notes.isEmpty { lines += [""] + notes }
        return lines
    }

    /// The table of one account and the sentences over it.
    private struct Held {
        let held: HeldEstimate, words: KeptWords
        let share: ShareOfAccount
        let name: String

        private var work: EstimateWork { held.work }

        private func ofWeek(_ work: Work) -> Double? { work.isEmpty ? 0 : share.percent(work, of: .week) }

        /// Why a part is on neither side of the judgement. One whose work has no price on this account has no figure here.
        private func out(_ place: Int) -> HeldEstimate.Out? {
            if case .failure(let why) = held.part(place) { return why }
            return estimated(place) == nil || took(place) == nil ? .noFigure : nil
        }

        private func estimated(_ place: Int) -> Double? { work.kept.lines[place].likely.flatMap(ofWeek) }

        private func took(_ place: Int) -> Double? { held.took(place).flatMap(ofWeek) }

        // MARK: - The judgement

        var judged: [String] {
            let places = words.order.filter { out($0) == nil }, unplanned = ofWeek(held.unplanned)
            let without = words.order.filter { out($0) != nil }
            guard !places.isEmpty else { return ["Nothing of this estimate can be held against what was taken, without \(reasons(without))."] + beside }
            guard held.hasLaunched else { return ["No agent was launched for this estimate, so nothing of it can be held against what was taken."] + beside }
            let took = places.reduce(0) { $0 + self.took($1)! } + (unplanned ?? 0), estimated = places.reduce(0) { $0 + self.estimated($1)! }
            let range = estimated * work.kept.ends.lowerBound...estimated * work.kept.ends.upperBound
            let ended = took < range.lowerBound - 1e-9 ? "below its range" : took > range.upperBound + 1e-9 ? "above its range" : "inside its range"
            let less = without.isEmpty ? "The" : "Without \(without.count == 1 && work.kept.lines[without[0]].who != .ownTurns ? "it" : "them") the"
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
                case .notKnown: "are not known"
                }
                return words.called(these) + ", which " + why
            }.joined(separator: ", and without ")
        }

        /// "Beside it, agents that these agents launched took 0.2%, which the estimate did not count."
        private var beside: [String] {
            func took(_ pieces: [WorkPiece], _ who: String) -> String? {
                pieces.isEmpty ? nil : "\(who) took \(ofWeek(EstimateWork.took(pieces)).map(EstimateNumbers.percent) ?? "an amount not known here")"
            }
            let said = [took(work.nested, "agents that these agents launched"), took(work.older, "messages to agents from before the estimate")].compactMap(\.self)
            return said.isEmpty ? [] : ["Beside it, \(FitText.list(said)), which the estimate did not count."]
        }

        // MARK: - The table

        var table: [[String]] {
            var rows = [["", "estimated", "took"]]
            for place in words.order {
                let line = work.kept.lines[place], label = words.label(place)
                rows.append([words.lines == nil ? "Part \(words.number(place)), \(EstimateText.opened(label))" : label, estimated(place).map(EstimateNumbers.percent) ?? "not known",
                             cell(line, place), note(line, place)])
            }
            let who = words.unplanned(work, isBeside: false)
            if !who.isEmpty { rows.append(["In no part", "none", ofWeek(held.unplanned).map(EstimateNumbers.percent) ?? "not known", who]) }
            return rows
        }

        private func cell(_ line: KeptEstimate.Line, _ place: Int) -> String {
            if case .ownWork = line.who { return "not told apart" }
            if case .ownTurns = line.who {} else if work.ofLine[place].isEmpty { return "none" }
            return took(place).map(EstimateNumbers.percent) ?? "not known"
        }

        private func note(_ line: KeptEstimate.Line, _ place: Int) -> String {
            let ran = work.ran(place)
            switch line.who {
            case .ownWork: return ""
            case .ownTurns:
                guard let turns = held.turns else { return "" }
                return EstimateNumbers.many(turns.requests, "request") + (line.requests.map { ", where about \(Whole.points($0)) \(Whole.points($0) == 1 ? "was" : "were") estimated" } ?? "")
            case .askedLater: return work.ofLine[place].isEmpty ? "" : KeptWords.messages(work.ofLine[place].count)
            case .agents(let agents):
                if ran < agents.lowest { return "\(ran == 0 ? "none" : "\(ran)") of \(agents.lowest == agents.highest ? "\(agents.lowest)" : "at least \(agents.lowest)") ran" }
                return agents.lowest < agents.highest ? "\(ran == 0 ? "none" : "\(ran)") ran" : ""
            }
        }
    }
}
