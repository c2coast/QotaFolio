import Foundation

/// Two layouts of one work, priced at one moment from one record: the first, and the work as changed. Their lines are paired by
/// id, and each of the two added lines with itself, so a line that keeps its place in the work keeps its id.
///
/// It holds work and no percent. `ComparisonOnAccount` says how far apart the two stand on an account and what size would turn
/// their order round, and `ComparisonText` says it.
public struct Comparison: Sendable {
    let first: Estimate, changed: Estimate
    /// The first's lines in its order, then those that only the changed one has.
    let pairs: [Pair]
    /// How many times the likely figure each draw takes when usual agents alone miss. What no plan knew of a work falls on both layouts
    /// of it, so it says nothing of their order.
    let missesOfAgents: [Double]
    private let estimator: Estimator

    enum Side: CaseIterable {
        case first, changed
        var other: Side { self == .first ? .changed : .first }
    }

    /// One line of the work as each layout has it, by its place there. One of the two is always there.
    struct Pair: Sendable {
        let id: LineID, first: Int?, changed: Int?
        subscript(_ side: Side) -> Int? { side == .first ? first : changed }
    }

    /// Prices both. A line of the changed one that is as it was and says no size has that of the first. What is refused is said before anything is read.
    ///
    /// - `files`: what the caller measured at the paths of both.
    /// - `runs` and `record`: of the thirty days before `now`.
    /// - `ended`: this person's earlier estimates whose work has ended. Empty when none is kept.
    public init(
        of first: Takeoff, beside changed: Takeoff, files: NamedFiles, session: CallingSession?, runs: [Run], record: WorkRecord, ended: [EndedEstimate], at now: Date
    ) throws(Unlike) {
        let changed = StandingLines(changed, beside: first, in: session).takeoff
        if let unlike = Unlike(first, changed, in: session) { throw unlike }
        estimator = Estimator(files, session, runs, record, ended, at: now)
        missesOfAgents = Draws.misses(estimator.learned.ofAgents)
        (self.first, self.changed) = (estimator.estimate(first), estimator.estimate(changed))
        pairs = Self.pairs(self.first.takeoff, self.changed.takeoff)
    }

    subscript(_ side: Side) -> Estimate { side == .first ? first : changed }

    func line(_ pair: Pair, _ side: Side) -> Takeoff.Line? { pair[side].map { self[side].takeoff.lines[$0] } }

    private static func pairs(_ first: Takeoff, _ changed: Takeoff) -> [Pair] {
        let place = { (id: LineID, takeoff: Takeoff) in takeoff.lines.firstIndex { $0.id == id } }
        return first.lines.enumerated().map { Pair(id: $1.id, first: $0, changed: place($1.id, changed)) }
            + changed.lines.enumerated().filter { place($1.id, first) == nil }.map { Pair(id: $1.id, first: nil, changed: $0) }
    }

    // MARK: - What differs

    /// Whether one agent of the line comes to the same in both, or the session's own work does. So do the added lines, whose
    /// figures alone can differ.
    func isSameWork(_ pair: Pair) -> Bool {
        guard let first = line(pair, .first), let changed = line(pair, .changed) else { return false }
        return first.isSameWork(as: changed, in: estimator.session)
    }

    /// The same work, and as much of it. An added line is the same when it has a figure in both and the two are equal: one that nothing
    /// sizes can differ, because it follows from the others.
    func isSame(_ pair: Pair) -> Bool {
        guard isSameWork(pair), let first = line(pair, .first), let changed = line(pair, .changed) else { return false }
        guard first.work == .added else { return first.isSameCount(as: changed) }
        guard let one = self.first.lines[pair.first!].likely, let other = self.changed.lines[pair.changed!].likely else { return false }
        return Set(one.keys).union(other.keys).allSatisfy { !Self.isLess(one[$0] ?? 0, other[$0] ?? 0) && !Self.isLess(other[$0] ?? 0, one[$0] ?? 0) }
    }

    /// Whether one amount is under another by more than the order that they were summed in makes of it.
    static func isLess(_ one: Double, _ other: Double) -> Bool { other - one > 1e-9 }

    /// The model and the effort that work in a line, those of the session in one of its own. None in an added line.
    func model(_ line: Takeoff.Line) -> Model? {
        line.asked(in: estimator.session).map { Model(family: $0.family, effort: $0.effort) }
    }

    /// Whether a part says one size in both and another usual agent stands behind it in each, of a model, an effort or a type of its own.
    func isOfAnotherUsual(_ pair: Pair) -> Bool {
        guard let first = line(pair, .first), let changed = line(pair, .changed), let size = first.size, size == changed.size, changed.saysSize == true else { return false }
        return first.asked(in: estimator.session) != changed.asked(in: estimator.session)
    }

    struct Model: Hashable { let family: FanOut.Family, effort: FanOut.Effort }

    // MARK: - Priced again

    /// What each line of one side takes when one of them is of another size. No draw is made for it.
    func likely(_ side: Side, _ place: Int, ofSize times: Double) -> [[FanOut.Family: Double]?] {
        var takeoff = self[side].takeoff
        takeoff.lines[place] = takeoff.lines[place].of(Takeoff.Size(times: times, why: ""))
        return estimator.likely(takeoff)
    }

    /// What the usual agent of a line's own model took, and what its tokens would take on the model that works there as changed. Nil
    /// for two of one model, and when fewer than five agents of the first's say their tokens.
    func sameTokens(_ pair: Pair) -> (here: [FanOut.Family: Double], there: [FanOut.Family: Double])? {
        guard let here = line(pair, .first)?.asked(in: estimator.session), let there = line(pair, .changed).flatMap(model), here.family != there.family else { return nil }
        return estimator.ladder.sameTokens(here, on: there.family, at: estimator.prices.price(of: there.family)).map { ([here.family: $0.here], [there.family: $0.there]) }
    }
}

extension Comparison {
    /// Why two layouts are not set beside each other. A size of 1 is counted at `Learned.sizeCorrection` of no size, so among the
    /// lines that differ every line of agents and of the session's own says a size, or none does. A line that is the same in both
    /// cancels, and a message is sized against past messages.
    public struct Unlike: Error, Equatable, CustomStringConvertible {
        public let description: String

        init?(_ first: Takeoff, _ changed: Takeoff, in session: CallingSession?) {
            var sized: [String] = [], unsized: [String] = []
            for pair in Comparison.pairs(first, changed) {
                let lines = [(pair.first.map { first.lines[$0] }, " in the first"), (pair.changed.map { changed.lines[$0] }, " as changed")]
                if let one = lines[0].0, let other = lines[1].0, one.isSameWork(as: other, in: session), one.isSameCount(as: other) { continue }
                let says = lines.compactMap { line, side in line.flatMap(\.saysSize).map { (saysSize: $0, side: side) } }
                // One name is enough for a line that is alike in both.
                let isTwice = says.count == 2 && says[0].saysSize != says[1].saysSize
                for one in isTwice ? says : Array(says.prefix(1)) {
                    let name = "\"\(pair.id.said)\"" + (isTwice ? one.side : "")
                    if one.saysSize { sized.append(name) } else { unsized.append(name) }
                }
            }
            guard !sized.isEmpty, !unsized.isEmpty else { return nil }
            description = "These two layouts are not set beside each other yet. Of the parts that differ, \(FitText.list(sized)) \(sized.count == 1 ? "says" : "say") a size and "
                + "\(FitText.list(unsized)) \(unsized.count == 1 ? "says" : "say") none, and work with a size is counted by another measure than work without. A size is what one agent of"
                + " the part takes against your usual agent of its model and effort: 1 is usual. With one on \(FitText.list(unsized)) too, the two can be compared."
        }
    }
}

private extension Takeoff.Line {
    /// Whether one agent of the line comes to what one of the other does. Why a size was said does not count, nor what the line
    /// `does`, nor who reads its reports.
    func isSameWork(as other: Takeoff.Line, in session: CallingSession?) -> Bool {
        size == other.size && isGivenAs(other, in: session) && agents.map { $0.count.three.map($0.times) } == other.agents.map { $0.count.three.map($0.times) }
    }
}

private extension Takeoff.Quantity {
    /// The lowest, the middle and the highest.
    var three: [Double] { [Double(lowest), middle, Double(highest)] }
}

extension Takeoff.Line {
    /// The size that the line says, of an agent or of the session's own work.
    var size: Double? { (agents?.size ?? own?.size)?.times }
}
