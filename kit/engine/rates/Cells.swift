import Foundation

/// The past work of one model in the order it ended: all of it, a cell for each effort, and one for each type at an effort.
///
/// What a cell held at any moment is found by halving. So the rung `kind` answers for a moment in the past by the very
/// arithmetic that it answers for now, and a past body of work can be said again from what had ended before it began.
struct Cells: Sendable {
    private let all: [PastWork]
    private var atEffort: [FanOut.Effort?: [PastWork]] = [:]
    private var ofType: [OfType: [PastWork]] = [:]

    private struct OfType: Hashable { let type: String, effort: FanOut.Effort? }

    /// Every moment, for a question about now.
    static let always = Date.distantPast..<Date.distantFuture

    /// `work`: of one model, in the order it ended.
    init(_ work: [PastWork]) {
        all = work
        for one in work {
            atEffort[one.effort, default: []].append(one)
            if let type = one.type { ofType[OfType(type: type, effort: one.effort), default: []].append(one) }
        }
    }

    /// What ended within `time`, at every effort.
    func ended(_ time: Range<Date>) -> ArraySlice<PastWork> { Self.ended(all, time) }

    /// The same at one effort. Nil is the cell of those whose effort is not on record.
    func ended(at effort: FanOut.Effort?, _ time: Range<Date>) -> ArraySlice<PastWork> { Self.ended(atEffort[effort] ?? [], time) }

    func ended(of type: String, at effort: FanOut.Effort?, _ time: Range<Date>) -> ArraySlice<PastWork> {
        Self.ended(ofType[OfType(type: type, effort: effort)] ?? [], time)
    }

    private static func ended(_ work: [PastWork], _ time: Range<Date>) -> ArraySlice<PastWork> {
        work[first(work, from: time.lowerBound)..<first(work, from: time.upperBound)]
    }

    /// The place of the first that ended at the moment or after it.
    private static func first(_ work: [PastWork], from moment: Date) -> Int {
        var low = 0, high = work.count
        while low < high {
            let middle = (low + high) / 2
            if work[middle].endedAt < moment { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

/// The past work of one kind and one model that a line is sized by.
struct Evidence: Sendable {
    let all: Cells
    /// Those of it that say their requests.
    let shaped: Cells

    /// In the order it ended.
    init(_ work: [PastWork]) { (all, shaped) = (Cells(work), Cells(work.filter { $0.shape != nil })) }
}
