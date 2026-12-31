import Foundation

extension Takeoff {
    /// A head-count in words, `6 opus high 60`, as a layout: a line for each group, of agents of no type that the session
    /// launches at once. Whoever typed it said the counts, and nothing of the work was read.
    public init(_ launch: FanOut) {
        self.init(
            name: FitText.said(launch), source: [], leftOut: [],
            lines: launch.groups.enumerated().map { place, group in
                Line(id: .layout("group \(place + 1)"), does: nil, quote: nil, work: .agents(Agents(
                    model: group.family, effort: group.effort, count: .stated(group.count), minutes: group.minutes)))
            },
            isHeadCount: true)
    }
}
