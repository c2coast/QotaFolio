import Foundation

/// The lines that follow from a layout, and that whoever lays out the work never writes. Written by hand they were
/// forgotten or counted twice, and the session's own part is among the largest of many a launch.
extension Takeoff {
    /// The layout with its added lines, which come last: what launching agents and reading their reports takes the session,
    /// one line for the whole layout, and what agents are asked after their first report. There is no first without agents
    /// that report to the session, and no second without a line that is asked later.
    ///
    /// - `asksLater`: whether this person's record says that agents are written to again.
    func withAddedLines(asksLater: Bool) -> Takeoff {
        let agents = lines.compactMap(\.agents)
        var all = self
        func add(_ id: LineID) { all.lines.append(Line(id: id, does: nil, quote: nil, work: .added)) }
        if agents.contains(where: { $0.to == nil }) { add(.handling) }
        if asksLater, lines.contains(where: isAskedLater) { add(.later) }
        return all
    }

    /// Whether what this person's agents are usually asked after their first report comes on top of a line. The layout says it
    /// itself, in an `again` line, for the line which that one names and for no other. A message is asked nothing later.
    func isAskedLater(_ line: Line) -> Bool {
        guard let agents = line.agents, agents.kind == .subagent, agents.again == nil else { return false }
        return !lines.contains { $0.agents?.again == line.id }
    }
}
