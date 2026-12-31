import Foundation

/// A kept estimate read while its work runs: what has ended in the place of what was said, and the rest sized again.
///
/// One more agent of a line is mostly what those of it that ended took, by `Ladder.oneMore`. A line of which none has ended stays as
/// it was estimated, because the miss of one line says nothing of another. What the session does itself is not told apart from
/// its other turns while it runs, so its lines stand as they were estimated too, and are in every figure.
struct EstimateReading {
    typealias Work = [FanOut.Family: Double]

    let work: EstimateWork
    /// In the kept estimate's order.
    let lines: [Line]
    /// The range that a layout of as many agents as have not ended gets today, and how many past bodies one made that way held.
    let learned: Learned, held: Int
    /// How many times the likely figure of what has not ended each draw takes.
    let misses: [Double]

    struct Line {
        let place: Int
        /// How many ended and say what one takes, and what they took together.
        let ended: Int, took: Double
        /// How many run, and how many are to come: the lowest and the highest number.
        let running: Int, toCome: ClosedRange<Int>
        /// What one more takes. Nil when nothing sized one and none has ended.
        let oneMore: Double?
        /// All that was taken so far, and what of it is by pieces that go no further.
        let spent: Work, settled: Work
        /// What the pieces that run come to in all, with those to come, and the same for each draw when a number is not known yet. Nil when
        /// nothing says it.
        let rest: (likely: Work, drawn: [FanOut.Family: [Double]])?

        /// The whole line as it now stands.
        var total: Work? { rest.map { settled.merging($0.likely, uniquingKeysWith: +) } }
        var hasEnded: Bool { rest.map { $0.likely.values.allSatisfy { $0 == 0 } && $0.drawn.isEmpty } ?? false }
    }

    /// - `past`: how far past bodies of work fell from what was said of them, as the record has it now.
    init(_ work: EstimateWork, past: PastMisses, at now: Date) {
        self.work = work
        let kept = work.kept
        var lines = kept.lines.indices.map { Self.line($0, of: work) }
        for place in lines.indices where kept.lines[place].who == .askedLater { lines[place] = Self.later(place, of: work, lines) }
        self.lines = lines

        // The agents that a past body of work would count: `Takeoff.agentsOfBodies`, of those that have not ended.
        let open = lines.reduce(0.0) { sum, line in
            guard let agents = kept.lines[line.place].agents, agents.again == nil, agents.kind != .pane, agents.to.map({ kept.lines[$0].agents?.kind == .pane }) ?? true else { return sum }
            return sum + Double(line.running) + line.toCome.middle
        }
        learned = past.learned(for: open, at: now)
        held = learned.rangeStandsOn.map { past.held($0.size, at: now) } ?? 0
        misses = Draws.misses(learned)
    }

    private static func line(_ place: Int, of work: EstimateWork) -> Line {
        let said = work.kept.lines[place], pieces = work.ofLine[place], taught = pieces.filter(\.teaches), running = pieces.filter { $0.state == .runs }
        let toCome = work.toCome(place), took = taught.reduce(0) { $0 + $1.units }
        let family = said.agents.flatMap { $0.family ?? pieces.first?.family }
        let oneMore = said.agents == nil ? nil : Ladder.oneMore(after: taught.count, took: took, said: said.one?.values.reduce(0, +))
        var rest: (Work, [FanOut.Family: [Double]])?
        if said.agents == nil {
            rest = said.likely.map { ($0, [:]) }
        } else if running.isEmpty, toCome.upperBound == 0 {
            rest = ([:], [:])
        } else if let family, let oneMore {
            // One that is out has not taken less than it has taken.
            let out = running.reduce(0) { $0 + max(oneMore, $1.units) }
            let drawn = toCome.lowerBound == toCome.upperBound ? [:]
                : [family: Draws.counts(from: toCome.lowerBound, to: toCome.upperBound, of: .layout("\(place)")).map { out + $0 * oneMore }]
            rest = ([family: out + toCome.middle * oneMore], drawn)
        }
        return Line(place: place, ended: taught.count, took: took, running: running.count, toCome: toCome, oneMore: oneMore,
                    spent: EstimateWork.took(pieces), settled: EstimateWork.took(pieces.filter { $0.state != .runs }), rest: rest)
    }

    /// What agents are asked later: at the rate it was estimated at, of what their lines now come to, and never below what it took.
    private static func later(_ place: Int, of work: EstimateWork, _ lines: [Line]) -> Line {
        let kept = work.kept, pieces = work.ofLine[place], spent = EstimateWork.took(pieces), settled = EstimateWork.took(pieces.filter { $0.state != .runs })
        let asked = lines.filter { kept.isAskedLater($0.place) && $0.rest != nil }
        func sum(_ work: Work) -> Double { work.values.reduce(0, +) }
        let launched = kept.lines.indices.filter(kept.isAskedLater).reduce(0) { $0 + sum(kept.lines[$1].likely ?? [:]) }
        let rate = launched > 0 ? sum(kept.lines[place].likely ?? [:]) / launched : 0

        let isOpen = asked.contains { !$0.rest!.drawn.isEmpty }
        var likely: Work = [:], drawn: [FanOut.Family: [Double]] = [:]
        for family in Set(asked.flatMap { $0.total!.keys }).union(spent.keys) {
            func left(_ total: Double) -> Double { max(rate * total, spent[family] ?? 0) - (settled[family] ?? 0) }
            likely[family] = left(asked.reduce(0) { $0 + ($1.total![family] ?? 0) })
            guard isOpen else { continue }
            drawn[family] = (0..<Draws.count).map { draw in
                left(asked.reduce(0) { $0 + ($1.settled[family] ?? 0) + ($1.rest!.drawn[family]?[draw] ?? $1.rest!.likely[family] ?? 0) })
            }
        }
        return Line(place: place, ended: 0, took: 0, running: pieces.count { $0.state == .runs }, toCome: 0...0, oneMore: nil, spent: spent, settled: settled, rest: (likely, drawn))
    }
}

private extension ClosedRange<Int> {
    var middle: Double { Double(lowerBound + upperBound) / 2 }
}

/// A reading on one account, in percent of its limits.
struct ReadingOnAccount {
    let reading: EstimateReading
    let share: ShareOfAccount

    /// What was taken outside the parts, by models that have a price here.
    private var unplanned: [EstimateReading.Work] {
        let work = reading.work
        return EstimateWork.took(work.inNoPart + work.nested + work.older).map { [$0.key: $0.value] }.filter { share.unpriced($0).isEmpty }
    }

    /// Whether a line has a figure here as it now stands.
    func isFigured(_ line: EstimateReading.Line) -> Bool { line.total.map { share.unpriced($0).isEmpty } ?? false }
    var missing: [Int] { reading.lines.filter { !isFigured($0) }.map(\.place) }

    /// What the whole comes to of a limit, what of it is taken, and what is left to take, each range by the draws of what has not ended.
    /// Its low end is never under what is taken. Nil as `ShareOfAccount.whole` is.
    func whole(of limit: Limit.Kind) -> (likely: Double, range: ClosedRange<Double>, spent: Double)? {
        let lines = reading.lines.filter(isFigured)
        func percent(_ work: [EstimateReading.Work]) -> Double? {
            let all = work.compactMap { $0.isEmpty ? nil : share.percent($0, of: limit) }
            return all.isEmpty ? nil : all.reduce(0, +)
        }
        let settled = percent(lines.map(\.settled) + unplanned), spent = percent(lines.map(\.spent) + unplanned) ?? 0
        let rest = share.whole(lines.map { $0.rest! }, times: reading.misses, of: limit)
        guard settled != nil || rest != nil else { return nil }
        let low = max(spent, (settled ?? 0) + (rest?.range.lowerBound ?? 0)), likely = (settled ?? 0) + (rest?.likely ?? 0)
        return (likely, min(low, likely)...max(likely, (settled ?? 0) + (rest?.range.upperBound ?? 0)), spent)
    }
}
