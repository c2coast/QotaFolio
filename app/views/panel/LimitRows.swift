import Graph
import Kit
import SwiftUI

/// The limits of one account at rest, a line each, as Kit says them: the limit's name, how much of it is used, a bar in
/// its level's colour, and its reset with its day. The verdict stands under it in a few words, so the card says whether
/// each limit lasts without a tap. A limit whose reset has passed keeps its line: its name, an empty bar, and Kit's
/// words in the reset's place.
///
/// One grid holds a card's lines, so its bars are of one length whatever a reset says: the longest reset sets the
/// column, which is never narrower than a usual one. The name, the percent and "used" take the same room on every card.
///
/// The card speaks every row in its one sentence, from each row's `spoken`, so the rows are hidden
/// from VoiceOver.
struct LimitRows: View {
    let rows: [AccountNow.Row]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(rows, id: \.limit) { row in
                GridRow {
                    // On each cell of the row, so the space above it is the row's.
                    Group { cells(row) }
                        .padding(.top, row.limit == rows.first?.limit ? 0 : Tokens.Panel.cardSpacing)
                }
                if case .read(let read) = row.state, let verdict = read.verdict {
                    // Outside a row, a view takes the grid's whole width and sets no column's.
                    small(verdict)
                        .foregroundStyle(.secondary)
                        .padding(.top, Tokens.Panel.verdictGap)
                        .padding(.leading, Tokens.Panel.nameColumn)
                }
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func cells(_ row: AccountNow.Row) -> some View {
        let read: AccountNow.Row.Read? = if case .read(let read) = row.state { read } else { nil }
        Text(row.title)
            .font(Tokens.Typography.label.font)
            .lineLimit(1)
            .frame(width: Tokens.Panel.nameColumn, alignment: .leading)
        Text(read?.percent ?? "")
            .font(Tokens.Typography.figure.font)
            .contentTransition(.numericText())
            .frame(width: Tokens.Panel.percentColumn, alignment: .trailing)
        Text("used")
            .font(Tokens.Typography.body.font)
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
            .opacity(read == nil ? 0 : 1)
        LevelBar(row)
            .frame(height: Tokens.Panel.barHeight)
            .padding(.leading, 10)
        reset(row.state)
            .padding(.leading, 4)
            .frame(minWidth: Tokens.Panel.resetColumn, alignment: .trailing)
            // Outside the frame, so that a longer reset is wider than the column's least and not cut to it.
            .fixedSize()
            .gridColumnAlignment(.trailing)
    }

    private func reset(_ state: AccountNow.Row.State) -> some View {
        switch state {
        case .read(let read): small(read.resets ?? "").foregroundStyle(.tertiary)
        case .reset(_, let words): small(words).foregroundStyle(.secondary)
        }
    }

    private func small(_ words: String) -> Text {
        Text(words).font(Tokens.Typography.captionFigures.font)
    }
}

/// A limit on a card of one line: its bar and the percent used. A limit whose reset has passed is an empty bar, with
/// no percent, because nothing has been read of it since.
struct LineGauge: View {
    let row: AccountNow.Row

    var body: some View {
        HStack(spacing: 8) {
            LevelBar(row)
                .frame(width: Tokens.Panel.lineBar, height: Tokens.Panel.barHeight)
            Text(percent)
                .font(Tokens.Typography.figure.font)
                .contentTransition(.numericText())
                .frame(width: Tokens.Panel.linePercent, alignment: .trailing)
        }
        .accessibilityHidden(true)
    }

    private var percent: String {
        if case .read(let read) = row.state { read.percent } else { "" }
    }
}

/// What is used of a limit, and nothing else: the fill in the level's colour in a recess of the
/// plate, square where it starts and round where the reading ends. A spent limit sits back. The
/// fill and the printed percent are the same number, so the level never rides on colour alone, and
/// the least fill is the bar's height, so one percent is a dot and not a sliver.
struct LevelBar: View {
    let used: Double
    let level: Level

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dark = scheme == .dark, increased = contrast == .increased
        let spent = Whole.left(used) == 0
        GeometryReader { geometry in
            let (width, height) = (geometry.size.width, geometry.size.height)
            ZStack(alignment: .leading) {
                Capsule().fill(Tokens.Surface.track(dark: dark, increased: increased).color(dark: dark))
                if used > 0 {
                    UnevenRoundedRectangle(bottomTrailingRadius: height / 2, topTrailingRadius: height / 2, style: .continuous)
                        .fill(level.colour(dark: dark, increased: increased).color(dark: dark)
                            .opacity(spent ? Tokens.Surface.spent(dark: dark, increased: increased) : 1))
                        .frame(width: max(height, width * min(used, 100) / 100))
                }
            }
            .clipShape(Capsule())
            .animation(reduceMotion ? Tokens.Motion.dissolve.animation : .smooth(duration: 0.6), value: used)
        }
        .accessibilityHidden(true)
    }
}

extension LevelBar {
    /// The bar of one limit's row. Once its reset has passed nothing of the new period is known, so the bar is empty.
    init(_ row: AccountNow.Row) {
        switch row.state {
        case .read(let read): self.init(used: read.used.value, level: read.level)
        case .reset: self.init(used: 0, level: .plenty)
        }
    }
}
