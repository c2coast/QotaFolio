import Foundation

/// The account of an estimate whose work has ended: what the work took beside what was said, and whether that is inside the range.
///
/// What the loop launched and no part has is judged with the parts, because leaving it out of the layout is the estimate's own
/// error, and the range was learned from works that hold every agent their session launched. What agents launched themselves is
/// named beside. A part that did not run, or that nothing can say, is taken out of both sides.
enum EstimateAccountText {
    typealias Work = EstimateReading.Work

    static func lines(_ work: EstimateWork, _ words: KeptWords, runs: [Run], on account: Account, _ accounts: EstimateAccounts, made: String) -> [String] {
        let held = Held(work: work, words: words, turns: OwnTurns(work, runs), share: accounts.share(account), name: account.name)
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
        let work: EstimateWork, words: KeptWords, turns: OwnTurns?
        let share: ShareOfAccount
        let name: String

        private func ofWeek(_ work: Work) -> Double? { work.isEmpty ? 0 : share.percent(work, of: .week) }

        /// Why a part is on neither side of the judgement.
        private enum Out: CaseIterable { case didNotRun, noFigure, notApart, notKnown }

        private func out(_ place: Int) -> Out? {
            let line = work.kept.lines[place]
            switch line.who {
            case .ownWork: return .notApart
            case .ownTurns where turns == nil: return .notKnown
            case .agents(let agents) where agents.lowest > 0 && work.ofLine[place].isEmpty: return .didNotRun
            case .agents, .ownTurns, .askedLater: return estimated(place) == nil || took(place) == nil ? .noFigure : nil
            }
        }

        private func estimated(_ place: Int) -> Double? { work.kept.lines[place].likely.flatMap(ofWeek) }

        private func took(_ place: Int) -> Double? {
            switch work.kept.lines[place].who {
            case .ownWork: nil
            case .ownTurns: turns.flatMap { ofWeek($0.work) }
            case .agents, .askedLater: ofWeek(EstimateWork.took(work.ofLine[place]))
            }
        }

        // MARK: - The judgement

        var judged: [String] {
            let places = words.order.filter { out($0) == nil }, unplanned = ofWeek(EstimateWork.took(work.inNoPart))
            let left = words.order.filter { out($0) != nil }
            guard !places.isEmpty else { return ["Nothing of this estimate can be held against what was taken, without \(reasons(left))."] + beside }
            let took = places.reduce(0) { $0 + self.took($1)! } + (unplanned ?? 0), estimated = places.reduce(0) { $0 + self.estimated($1)! }
            let range = estimated * work.kept.ends.lowerBound...estimated * work.kept.ends.upperBound
            let ended = took < range.lowerBound - 1e-9 ? "below its range" : took > range.upperBound + 1e-9 ? "above its range" : "inside its range"
            // A part that did not run took nothing, so it is taken from the estimate alone. The others are in neither figure.
            let idle = left.filter { out($0) == .didNotRun }, without = left.filter { !idle.contains($0) }
            let less = (without.isEmpty ? [] : [without.count == 1 && work.kept.lines[without[0]].who != .ownTurns ? "it" : "them"]) + (idle.isEmpty ? [] : [reasons(idle)])
            return ["On \(name)'s week it took \(EstimateNumbers.percent(took))\(without.isEmpty ? "" : " without \(reasons(without))"). "
                + (less.isEmpty ? "The" : "Without \(less.joined(separator: " and without "))\(idle.isEmpty ? "" : ",") the")
                + " estimate was \(EstimateNumbers.about(estimated, range)), so it ended \(ended)."
                + (unplanned == nil ? " What ran in no part is not in that, because too little work of its model is on record on this account." : "")] + beside
        }

        private func reasons(_ places: [Int]) -> String {
            Out.allCases.compactMap { reason in
                let these = places.filter { out($0) == reason }
                guard !these.isEmpty else { return nil }
                let why = switch reason {
                case .didNotRun: "did not run"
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
            if !who.isEmpty { rows.append(["In no part", "none", ofWeek(EstimateWork.took(work.inNoPart)).map(EstimateNumbers.percent) ?? "not known", who]) }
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
                guard let turns else { return "" }
                return EstimateNumbers.many(turns.requests, "request") + (line.requests.map { ", where about \(Whole.points($0)) \(Whole.points($0) == 1 ? "was" : "were") estimated" } ?? "")
            case .askedLater: return work.ofLine[place].isEmpty ? "" : KeptWords.messages(work.ofLine[place].count)
            case .agents(let agents):
                if ran < agents.lowest { return "\(ran == 0 ? "none" : "\(ran)") of \(agents.lowest == agents.highest ? "\(agents.lowest)" : "at least \(agents.lowest)") ran" }
                return agents.lowest < agents.highest ? "\(ran == 0 ? "none" : "\(ran)") ran" : ""
            }
        }
    }
}

/// What the session's own turns took while the agents that it launched ran: its requests, by the rule that they were estimated by, each at
/// the mean of the loop's turns that overlap the work.
private struct OwnTurns {
    /// The requests while agents ran.
    let requests: Int
    let work: EstimateReading.Work

    /// Nil when the runs do not say it: with a pane among the lines, whose turns do not say the loop's count, when an agent that ended does
    /// not say it, when none ran, and when no turn of the loop is on record.
    init?(_ work: EstimateWork, _ runs: [Run]) {
        guard !work.kept.lines.contains(where: { $0.agents?.kind == .pane }) else { return nil }
        let pieces = (work.ofLine.joined() + work.inNoPart).filter { $0.parent == work.kept.loop }, end = pieces.map(\.endedAt).max()
        let workflows = Set(pieces.filter { $0.kind == .workflow }.map { $0.turns[0].workflow }).count
        // A pane that nobody laid out says no count either.
        guard let end, let stretches = SessionHabits.requests(around: pieces.filter { $0.kind != .workflow && $0.state == .ended }.map { $0.turns[0] }) else { return nil }
        let prices = ModelPrices(runs, []), turns = runs.filter { ($0.kind == .main || $0.kind == .pane) && $0.agent == work.kept.loop && $0.endedAt >= work.kept.at && $0.startedAt <= end }
        let made = turns.reduce(0) { $0 + $1.requests }
        guard made > 0, stretches.stretches + workflows > 0 else { return nil }
        // Each stretch has one more, the request that launched it, and a workflow has that one and the one it wakes the session for.
        let all = Double(stretches.made + stretches.stretches + 2 * workflows) / Double(made)
        requests = stretches.made + workflows
        self.work = turns.reduce(into: [:]) { sum, turn in
            if let family = prices.family(of: turn.model), let units = prices.units(of: turn) { sum[family, default: 0] += units * all }
        }
    }
}
