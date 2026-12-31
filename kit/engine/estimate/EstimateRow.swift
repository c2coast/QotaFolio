import Foundation

/// One estimate as the record keeps it, a row of the table `estimate`: its number, when it was made, the loop that asked, what was said, when that loop
/// said that the work was over, and what the work took.
///
/// While it has its loop it is open: what its work took is worked out from the runs, again at each request that reads them. A row without one is settled, and nothing is
/// written to it again. Settling takes out the two things that can point to something of the person's: the loop, which names a file of
/// Claude Code's, and each type of agent, which can be the name of an agent that he made. From then on a row is numbers and Claude Code's own words.
public struct EstimateRow: Sendable, Equatable {
    public let number: Int
    public private(set) var loop: String?
    public private(set) var said: KeptEstimate
    public internal(set) var overAt: Date?
    /// Nil until the loop has launched an agent for the estimate.
    public internal(set) var took: EstimateAccount?

    /// From the columns of a row. Nil for one that this build cannot read, which a later build wrote and which is to be left as it is.
    public init?(number: Int, at: Date, loop: String?, said: String, overAt: Date?, took: String?) {
        guard let kept = KeptEstimate(json: said, at: at) else { return nil }
        let account = took.flatMap { EstimateAccount(json: $0, of: kept) }
        guard (account == nil) == (took == nil) else { return nil }
        (self.number, self.loop, self.said, self.overAt, self.took) = (number, loop, kept, overAt, account)
    }

    public var saidJSON: String { said.json }
    public var tookJSON: String? { took?.json }
    public var isSettled: Bool { loop == nil }

    /// Finished with: what it took is final.
    public func settled() -> EstimateRow {
        var row = self
        (row.loop, row.said, row.took) = (nil, said.withoutTypes(), took?.withoutTypes())
        return row
    }

    /// What the next estimates learn from it. Nil while the loop has not said that its work was over, while an agent of it runs, and when nothing was said or taken.
    var ended: EndedEstimate? {
        guard let took, let held = took.held, let end = took.endedAt else { return nil }
        return EndedEstimate(endedAt: end, said: held.said, took: held.took, ends: said.ends)
    }

    /// Works out from the runs what an open one took, and settles it when nothing that comes now is of its work any more.
    ///
    /// The runs are kept for thirty days. One that was made before the first of them is settled with what it took when they were last there.
    mutating func work(outFrom pieces: WorkPieces) -> EstimateWork? {
        guard let loop else { return nil }
        guard pieces.now.timeIntervalSince(said.at) <= Self.kept else {
            if overAt != nil { took?.hold(against: said) }
            self = settled()
            return nil
        }
        let work = EstimateWork(said, by: loop, among: pieces, overAt: overAt)
        took = work.hasLaunched ? EstimateAccount(work, among: pieces) : nil
        if work.isLongOver { self = settled() }
        return work
    }

    /// How long a run is kept, and an estimate that nothing was launched for: thirty days.
    public static let kept: TimeInterval = 30 * 86_400
}
