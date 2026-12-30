import Kit
import SwiftUI

/// The widths of the columns of a card's limits, worked out over all its rows, so its bars are of one length whatever a
/// name or a reset says. The longest name sets its column and the longest reset sets its own, and neither is narrower
/// than a usual one. The bar has the rest. It gives way down to its shortest, and then the name does.
nonisolated struct LimitColumns: Equatable, Sendable {
    let name: Double
    let figure: Double
    let bar: Double
    let reset: Double

    /// `names` and `resets` are the widths of the words, and `figure` is the room of a percent and the word used. With no
    /// width to fit, every name is whole over the shortest bar.
    init(width: Double?, names: [Double], figure: Double, resets: [Double]) {
        self.figure = figure
        let reset = max(Tokens.Panel.resetColumn, resets.max() ?? 0)
        self.reset = reset
        let whole = max(Tokens.Panel.nameColumn, (names.max() ?? 0) + Self.nameGap)
        let free = width.map { max(0, $0 - figure - reset - Self.barGap) } ?? whole + Tokens.Panel.shortestBar
        name = min(whole, max(0, free - Tokens.Panel.shortestBar))
        bar = free - name
    }

    var width: Double { name + figure + Self.barGap + bar + reset }
    /// The room of a name's own words.
    var nameWords: Double { max(0, name - Self.nameGap) }

    /// The least space after a name, where a percent of three digits comes nearest to it.
    static let nameGap = 6.0
    /// The space between the word used and the bar.
    static let barGap = 10.0
}

/// Lays the cells of a card's limits in those columns, a line for each limit, with its verdict under it from the
/// percent's column on. The cells come limit by limit, each name first.
nonisolated struct LimitTable: Layout {
    /// Which cell of its limit a view is.
    enum Cell: LayoutValueKey, Sendable {
        case name, figure, bar, reset, verdict
        static let defaultValue = Cell.name
    }

    private typealias Line = [Cell: LayoutSubview]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(subviews), columns = columns(lines, in: proposal.width.map(Double.init))
        return CGSize(width: columns.width, height: heights(lines).reduce(0) { $0 + $1.line + $1.verdict }
            + Tokens.Panel.cardSpacing * Double(max(0, lines.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let lines = lines(subviews), columns = columns(lines, in: bounds.width)
        let figureEnd = bounds.minX + columns.name + columns.figure, bar = figureEnd + LimitColumns.barGap
        var y = bounds.minY
        for (line, height) in zip(lines, heights(lines)) {
            let middle = y + height.line / 2
            line[.name]?.place(at: CGPoint(x: bounds.minX, y: middle), anchor: .leading, proposal: ProposedViewSize(width: columns.nameWords, height: nil))
            line[.figure]?.place(at: CGPoint(x: figureEnd, y: middle), anchor: .trailing, proposal: .unspecified)
            line[.bar]?.place(at: CGPoint(x: bar, y: middle), anchor: .leading, proposal: ProposedViewSize(width: columns.bar, height: nil))
            line[.reset]?.place(at: CGPoint(x: bar + columns.bar + columns.reset, y: middle), anchor: .trailing, proposal: .unspecified)
            line[.verdict]?.place(at: CGPoint(x: bounds.minX + columns.name, y: y + height.line + Tokens.Panel.verdictGap), anchor: .topLeading,
                                  proposal: .unspecified)
            y += height.line + height.verdict + Tokens.Panel.cardSpacing
        }
    }

    private func lines(_ subviews: Subviews) -> [Line] {
        subviews.reduce(into: []) { lines, view in
            let cell = view[Cell.self]
            if cell == .name { lines.append([:]) }
            lines[lines.endIndex - 1][cell] = view
        }
    }

    private func columns(_ lines: [Line], in width: Double?) -> LimitColumns {
        func widths(_ cell: Cell) -> [Double] { lines.compactMap { $0[cell].map { Double($0.sizeThatFits(.unspecified).width) } } }
        return LimitColumns(width: width, names: widths(.name), figure: widths(.figure).max() ?? 0, resets: widths(.reset))
    }

    /// Each limit's line, as high as its highest words, and what its verdict adds under it.
    private func heights(_ lines: [Line]) -> [(line: Double, verdict: Double)] {
        func height(_ view: LayoutSubview) -> Double { view.sizeThatFits(.unspecified).height }
        return lines.map { line in
            let words = [line[.name], line[.figure], line[.reset]].compactMap(\.self)
            return (words.map(height).max() ?? 0, line[.verdict].map { Tokens.Panel.verdictGap + height($0) } ?? 0)
        }
    }
}
