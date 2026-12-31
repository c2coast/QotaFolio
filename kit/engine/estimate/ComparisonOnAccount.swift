import Foundation

/// How two layouts of one work stand on one account's week: what each part takes in both, how far the two are apart in what
/// differs, and which size would turn their order round.
///
/// No share of times is said, because none holds where it matters. Over all pairs of past works the dearer one nearly always
/// came out dearer, and least of all in those where fewer and dearer agents stood against more and cheaper ones.
struct ComparisonOnAccount {
    typealias Side = Comparison.Side
    typealias Pair = Comparison.Pair

    let comparison: Comparison
    private let first: EstimateOnAccount, changed: EstimateOnAccount

    init(_ comparison: Comparison, on account: Account, _ accounts: EstimateAccounts) {
        (self.comparison, first, changed) = (comparison, accounts.on(account, comparison.first), accounts.on(account, comparison.changed))
    }

    subscript(_ side: Side) -> EstimateOnAccount { side == .first ? first : changed }

    // MARK: - A part

    /// What a side has of a part: nothing, work with no figure here, or its percent of the week.
    enum Share: Equatable {
        case none, notKnown, percent(Double)
        var value: Double { if case .percent(let percent) = self { percent } else { 0 } }
    }

    func share(_ pair: Pair, _ side: Side) -> Share {
        guard let place = pair[side] else { return .none }
        return self[side].ofWeek(place).map(Share.percent) ?? .notKnown
    }

    /// The larger of what the two take.
    func most(_ pair: Pair) -> Double { max(share(pair, .first).value, share(pair, .changed).value) }

    /// The parts of a side that have no figure here.
    func missing(_ side: Side) -> [Pair] { comparison.pairs.filter { share($0, side) == .notKnown } }

    /// Those that leave the order unknown. A part that is the same in both cancels, with a figure or without.
    var unordered: [Pair] { comparison.pairs.filter { pair in !comparison.isSame(pair) && Side.allCases.contains { share(pair, $0) == .notKnown } } }

    // MARK: - The order

    func whole(_ side: Side) -> Double { comparison.pairs.reduce(0) { $0 + share($1, side).value } }

    /// What only this side has: of a part with the same work in both what is over the other's, and of any other all of it.
    func alone(_ side: Side) -> Double {
        comparison.pairs.reduce(0) { sum, pair in
            let own = share(pair, side).value, over = comparison.isSameWork(pair) ? own - share(pair, side.other).value : own
            return Comparison.isLess(0, over) ? sum + over : sum
        }
    }

    /// The range of what only this side has, as far as usual agents miss, by the draws of its own numbers not known yet. What the other has of the same work is taken from every
    /// draw, so an end is under nothing where a number not known yet can come out below the other's.
    private func range(_ side: Side) -> ClosedRange<Double> {
        let lines = comparison.pairs.filter { !comparison.isSame($0) }.flatMap { pair -> [(likely: [FanOut.Family: Double], drawn: [FanOut.Family: [Double]])] in
            guard let place = pair[side], case .percent(let own) = share(pair, side), let likely = self[side].estimate.lines[place].likely else { return [] }
            let line = (likely, self[side].estimate.lines[place].spread?.drawn ?? [:])
            guard comparison.isSameWork(pair), let there = pair[side.other], case .percent(let other) = share(pair, side.other) else { return [line] }
            let common = own < other ? likely : self[side.other].estimate.lines[there].likely ?? [:]
            return [line, (common.mapValues { -$0 }, [:])]
        }
        return self[side].share.whole(lines, times: comparison.missesOfAgents, of: .week)?.range ?? 0...0
    }

    /// Whether the ranges of what each side has alone overlap. While they do, the order can come out the other way round. Where neither
    /// side is likely to have anything alone, whether a number not known yet can still set the two apart.
    var canTurn: Bool {
        let (first, changed) = (range(.first), range(.changed))
        guard alone(.first) > 0 || alone(.changed) > 0 else { return [first, changed].contains { Comparison.isLess($0.lowerBound, $0.upperBound) } }
        return first.overlaps(changed)
    }

    /// The size of one part at which the order is the other way round.
    struct Turn {
        let pair: Pair, side: Side
        /// Whether the part stands in both layouts, so that a text has to say in which one its size moves, and whether it says the
        /// same size in both, so that its number is what differs.
        let isInBoth: Bool, isByCount: Bool
        let size: Double, said: Double
        /// Whether smaller ones turn it, and not larger ones.
        let isOrLess: Bool
    }

    /// The part that differs, says a size and takes the most, at the nearest size that turns the order. The size is the one thing
    /// here that nobody can test and the reader can judge. Of a part that has the same size in both and another count, it moves
    /// where the agents are fewer, because the question is whether each of them then does more. Any other moves where it takes
    /// more. Nil when no size from 0.1 to 10 turns the order.
    var turn: Turn? {
        let sized = comparison.pairs.filter { pair in !comparison.isSame(pair) && Side.allCases.contains { comparison.line(pair, $0)?.size != nil } }
        guard let pair = sized.max(by: { most($0) < most($1) }) else { return nil }
        let lines = Side.allCases.map { comparison.line(pair, $0) }, counts = lines.map { $0?.agents?.count.middle }
        let isByCount = lines[0]?.size == lines[1]?.size && counts[0] != nil && counts[1] != nil && counts[0] != counts[1]
        let isFirst = isByCount ? counts[0]! < counts[1]! : share(pair, .first).value > share(pair, .changed).value
        let side: Side = isFirst ? .first : .changed
        guard let place = pair[side], let said = comparison.line(pair, side)?.size else { return nil }

        let own = whole(side), other = whole(side.other), isOrLess = Comparison.isLess(other, own)
        guard isOrLess || Comparison.isLess(own, other) else { return nil }
        func turns(_ tenths: Int) -> Bool {
            let whole = comparison.likely(side, place, ofSize: Double(tenths) / 10).reduce(0) { $0 + ($1.flatMap(self[side].ofWeek) ?? 0) }
            return isOrLess ? Comparison.isLess(whole, other) : Comparison.isLess(other, whole)
        }
        // Between one that turns it and one that does not, halved until they are neighbours.
        var no = Int((said * 10).rounded()), yes = isOrLess ? 1 : 100
        guard no != yes, turns(yes) else { return nil }
        while abs(yes - no) > 1 {
            let middle = (yes + no) / 2
            if turns(middle) { yes = middle } else { no = middle }
        }
        return Turn(pair: pair, side: side, isInBoth: lines.allSatisfy { $0 != nil }, isByCount: isByCount, size: Double(yes) / 10, said: said, isOrLess: isOrLess)
    }

    // MARK: - What no record tells

    /// The parts with the same agents, or messages, and fewer of them on a side.
    func fewer(_ side: Side) -> [Pair] {
        comparison.pairs.filter { pair in
            guard comparison.isSameWork(pair), let own = comparison.line(pair, side)?.agents, let other = comparison.line(pair, side.other)?.agents else { return false }
            return own.count.middle < other.count.middle
        }
    }

    /// The lines of which a side has something alone.
    private func linesAlone(_ side: Side) -> [Int] {
        comparison.pairs.filter { pair in
            comparison.isSameWork(pair) ? Comparison.isLess(share(pair, side.other).value, share(pair, side).value) : pair[side] != nil
        }.compactMap { $0[side] }
    }

    /// What each side takes the session to do itself, when one of them has such work alone and the other has agents in its place.
    var ownWork: [(side: Side, work: [Estimate.OnRequests])]? {
        let own = Side.allCases.map { side in
            (side: side, work: linesAlone(side).compactMap { if case .session(let own) = comparison[side].lines[$0].basis { own } else { nil } })
        }
        let isAgainstAgents = own.contains { one in
            !one.work.isEmpty && linesAlone(one.side.other).contains { comparison[one.side.other].takeoff.lines[$0].agents != nil }
        }
        return isAgainstAgents ? own.filter { !$0.work.isEmpty } : nil
    }

    /// Whether what each side has alone is done by other models or at other efforts. A side with nothing of its own compares none.
    var isOnOtherModels: Bool {
        func models(_ side: Side) -> Set<Comparison.Model> { Set(linesAlone(side).compactMap { comparison.model(comparison[side].takeoff.lines[$0]) }) }
        let (first, changed) = (models(.first), models(.changed))
        return !first.isEmpty && !changed.isEmpty && first != changed
    }

    /// What the tokens of a part's usual agent in the first layout come to on the model that works there as changed, over what they
    /// come to on its own.
    func sameTokens(_ pair: Pair) -> Double? {
        guard let tokens = comparison.sameTokens(pair), let here = first.ofWeek(tokens.here), let there = first.ofWeek(tokens.there), here > 0 else { return nil }
        return there / here
    }
}
