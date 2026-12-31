import Foundation

/// How near the engine comes on a record: past work said again as it would have been said then, and held against what it
/// took. `tools/estimate --score` prints it.
///
/// It gives no verdict, because what is good depends on the record, and it says no name, no account and no type. The work of
/// the past had no layout, so what is scored is the agents alone: neither the session's own part, nor a size and what the
/// engine allows for one.
public struct EstimateScore {
    /// The three ways of saying what work will take.
    private enum Way: String, CaseIterable {
        case projection = "today's projection", usual = "usual agents", engine = "the engine"
    }

    private struct Said {
        let likely: Double
        /// In times the likely figure.
        let range: ClosedRange<Double>
    }

    /// One piece of past work, what each way would have said of it, and what it took.
    private struct Past {
        let took: Double, isNested: Bool
        /// Its agents' models with their efforts. Two pieces with the same are twins.
        let mix: [String]
        let said: [Way: Said]
    }

    private let launches: [Past], bodies: [Past]

    /// `runs` and `agentRuns`: all that a record holds, whatever its age, by their end.
    public init(runs: [Run], agentRuns: [AgentRun]) {
        let prices = ModelPrices(runs.map(\.model) + agentRuns.map(\.model))
        let past = PastAgents(runs, agentRuns, prices: prices, at: .distantFuture)
        let bodies = PastBody.bodies(of: past), replay = Replay(past, bodies)
        launches = Self.launches(of: past).compactMap(replay.said)
        self.bodies = bodies.compactMap(replay.said)
    }

    /// Launches as the public launch test cuts them: three agents or more of one lead, an agent too, each started within a
    /// minute of the one before.
    private static func launches(of past: PastAgents) -> [PastBody] {
        PastBody.cut(past.agents) { launch, next in next.startedAt.timeIntervalSince(launch.agents.last!.startedAt) > 60 }.filter { $0.agents.count >= 3 }
    }

    /// The record as it was when a piece of work began: the thirty days before.
    private struct Replay {
        private let ladder: Ladder, bodies: [PastBody], families: ModelFamilies
        private let agents: [PastWork]

        init(_ past: PastAgents, _ bodies: [PastBody]) {
            (ladder, self.bodies, agents) = (Ladder(past), bodies, past.launches)
            families = ModelFamilies(WorkRecord(spend: [], runs: agents.map { Self.row($0, effort: nil) }, readings: []))
        }

        /// Nil when one of its agents had fewer than five of its model before it.
        func said(_ work: PastBody) -> Past? {
            let now = work.startedAt, since = now.addingTimeInterval(-WorkRecord.window)
            guard let usual = ladder.said(of: work.agents, endedIn: since..<now), let projection = projection(work.agents, since..<now),
                  work.took > 0, usual > 0, projection > 0 else { return nil }
            let known = bodies.prefix { now.timeIntervalSince($0.endedAt) >= PastBody.quiet }
            let learned = PastMisses(known, ladder, since: since).learned(with: [], at: now)
            return Past(
                took: work.took, isNested: work.isNested, mix: work.agents.map { "\(ModelName($0.model).short) \($0.effort?.rawValue ?? "")" }.sorted(),
                said: [.projection: Said(likely: projection, range: 1 / Projection.higher...Projection.higher), .usual: Said(likely: usual, range: 0.5...2),
                       .engine: Said(likely: usual * learned.level, range: learned.ofAgents.ends)])
        }

        /// What the text of `FitText` stands on, from the same past agents that the engine has.
        private func projection(_ agents: [PastWork], _ time: Range<Date>) -> Double? {
            var sum = 0.0
            for (like, alike) in Dictionary(grouping: agents, by: { Kind(family: $0.family, effort: $0.effort) }) {
                // A projection is asked for an effort by its name, and an agent on record may say none. So the ones at the effort of
                // these agents are all named one effort here, and the others none.
                let rows = self.agents.filter { time.contains($0.endedAt) && $0.family == like.family }.map { Self.row($0, effort: $0.effort == like.effort ? .high : nil) }
                let group = FanOut.Group(count: alike.count, family: like.family, effort: .high, minutes: nil)
                guard let one = AgentAverage(of: group, in: rows, families: families) else { return nil }
                sum += Double(alike.count) * one.dollars
            }
            return sum
        }

        private struct Kind: Hashable { let family: FanOut.Family, effort: FanOut.Effort? }

        private static func row(_ work: PastWork, effort: FanOut.Effort?) -> AgentRun {
            AgentRun(agent: "", model: work.model, effort: effort?.rawValue, startedAt: work.startedAt, endedAt: work.endedAt, dollars: work.units)
        }
    }

    // MARK: - The table

    /// The score as a person reads it.
    public var text: String {
        let sets = [("Launches of three agents or more, each started within a minute of the one before, by anyone", launches),
                    ("Of those, by a session or a pane", launches.filter { !$0.isNested }),
                    ("Bodies of work of three agents or more", bodies.filter { $0.mix.count >= 3 }),
                    ("Bodies of work of any count", bodies)]
        return ([Self.head] + sets.map { Self.table($0, $1) } + [Self.columns.map { "\($0.name): \($0.means)." }.joined(separator: "\n")]).joined(separator: "\n\n")
    }

    private static let head = """
        How near QotaFolio's estimates come on this record. Each launch of agents, and each body of work, which is what one session or pane launched until ten quiet minutes, is said again from only the thirty days before it began, and held against what its agents took. One with an agent that could not be sized then is left out. The app's store keeps thirty days of runs, so its early work is said from less.
        Past work has no size that a layout gave it, so the \(EstimateNumbers.tenths(Learned.sizeCorrection)) by which the engine corrects such a size is not scored here, and neither is a session's own part.

        \(Way.projection.rawValue): the mean of the latest agents of the model at the effort, with three times that as the top and a third of it as the bottom.
        \(Way.usual.rawValue): what the engine says with nothing learned from past bodies of work, from half to twice.
        \(Way.engine.rawValue): the same at the level, and with the range, that past bodies of work set. An estimate's own range is wider, by what a layout leaves out or guesses, which no past work says.
        """

    private struct Column: Sendable {
        let name: String, means: String
        let value: @Sendable ([Past], Way) -> String
    }

    private static let columns = [
        Column(name: "off by", means: "how many times too high or too low the likely figure was, at the middle") { past, way in
            hundredths(exp2(past.map { abs(miss($0, way)) }.middle!))
        },
        Column(name: "within twice", means: "how many were off by less than two times") { past, way in share(past) { abs(miss($0, way)) < 1 } },
        Column(name: "said/took", means: "all that was said over all that was taken") { past, way in
            hundredths(past.reduce(0) { $0 + $1.said[way]!.likely } / past.reduce(0) { $0 + $1.took })
        },
        Column(name: "took more", means: "how many took more than the likely figure") { past, way in share(past) { miss($0, way) > slip } },
        Column(name: "in range", means: "how many took what lies in the range") { past, way in share(past) { !isAbove($0, way) && !isBelow($0, way) } },
        Column(name: "above", means: "how many took more than its top") { past, way in share(past) { isAbove($0, way) } },
        Column(name: "below", means: "how many took less than its bottom") { past, way in share(past) { isBelow($0, way) } },
        Column(name: "top/bottom", means: "the range's top over its bottom, at the middle") { past, way in
            String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), past.map { $0.said[way]!.range.upperBound / $0.said[way]!.range.lowerBound }.middle!)
        },
        Column(name: "dearer twin", means: "of two with as many agents on the same models at the same efforts, how often the one that took more was said to take more. A tie counts a half") { past, way in
            twins(past, way)
        },
    ]

    private static func table(_ title: String, _ past: [Past]) -> String {
        guard !past.isEmpty else { return title + ": none that the record before it can say." }
        let rows = [[""] + columns.map(\.name)] + Way.allCases.map { way in [way.rawValue] + columns.map { $0.value(past, way) } }
        let widths = rows[0].indices.map { column in rows.map { $0[column].count }.max()! }
        return ([title + ": \(past.count)"] + rows.map { row in
            "  " + zip(row, widths).enumerated().map { place, cell in
                let space = String(repeating: " ", count: cell.1 - cell.0.count)
                return place == 0 ? cell.0 + space : space + cell.0
            }.joined(separator: "  ")
        }).joined(separator: "\n")
    }

    /// The power of two that what it took is of what was said.
    private static func miss(_ past: Past, _ way: Way) -> Double { log2(past.took / past.said[way]!.likely) }
    private static func isAbove(_ past: Past, _ way: Way) -> Bool { miss(past, way) > log2(past.said[way]!.range.upperBound) + slip }
    private static func isBelow(_ past: Past, _ way: Way) -> Bool { miss(past, way) < log2(past.said[way]!.range.lowerBound) - slip }

    /// Two sums of the same work differ in their last digits, and that is no difference.
    private static let slip = 1e-9

    /// "0.59 of 793 pairs". Two that took the same have no dearer one and are no pair.
    private static func twins(_ past: [Past], _ way: Way) -> String {
        var right = 0.0, pairs = 0
        for alike in Dictionary(grouping: past, by: \.mix).values {
            for (place, one) in alike.enumerated() {
                for other in alike[(place + 1)...] {
                    let took = log2(one.took / other.took), said = log2(one.said[way]!.likely / other.said[way]!.likely)
                    guard abs(took) > slip else { continue }
                    pairs += 1
                    right += abs(said) <= slip ? 0.5 : (said > 0) == (took > 0) ? 1 : 0
                }
            }
        }
        return pairs == 0 ? "no pairs" : "\(hundredths(right / Double(pairs))) of \(EstimateNumbers.many(pairs, "pair"))"
    }

    private static func share(_ past: [Past], _ holds: (Past) -> Bool) -> String { "\(Whole.points(100 * Double(past.count(where: holds)) / Double(past.count)))%" }

    private static func hundredths(_ value: Double) -> String { EstimateNumbers.hundredths(value) }
}
