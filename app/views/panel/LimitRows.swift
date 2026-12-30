import Graph
import Kit
import SwiftUI

/// The limits of one account at rest, a line each, as Kit says them: the limit's name, how much of it is used, a bar in
/// its level's colour, and its reset with its day. The verdict stands under it in a few words, so the card says whether
/// each limit lasts without a tap. A verdict that the limit runs out is a warning, and has the weight a card's note has
/// when it warns. "spent" keeps the quiet ink, because the full bar and the 100% beside it have said it: the weight is for what
/// the row's numbers do not show. A limit whose reset has passed keeps its line: its name, an empty bar, and Kit's words in the reset's
/// place.
///
/// One table holds a card's lines, so its bars are of one length: `LimitColumns` says how wide each column is. A name that
/// is cut has it whole in its tooltip.
///
/// The card speaks every row in its one sentence, from each row's `spoken`, so the rows are hidden
/// from VoiceOver.
struct LimitRows: View {
    let rows: [AccountNow.Row]

    var body: some View {
        LimitTable {
            ForEach(rows, id: \.limit) { cells($0) }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func cells(_ row: AccountNow.Row) -> some View {
        let read: AccountNow.Row.Read? = if case .read(let read) = row.state { read } else { nil }
        Text(row.title)
            .font(Tokens.Typography.label.font)
            .lineLimit(1)
            // A provider tells two of its limits apart by the end of the name as often as by its start.
            .truncationMode(.middle)
            .help(row.title)
            .layoutValue(key: LimitTable.Cell.self, value: .name)
        HStack(spacing: 0) {
            Text(read?.percent ?? "")
                .font(Tokens.Typography.figure.font)
                .contentTransition(.numericText())
                .frame(width: Tokens.Panel.percentColumn, alignment: .trailing)
            UsedWord(shows: read != nil)
        }
        .layoutValue(key: LimitTable.Cell.self, value: .figure)
        LevelBar(row)
            .frame(height: Tokens.Panel.barHeight)
            .layoutValue(key: LimitTable.Cell.self, value: .bar)
        reset(row.state)
            .padding(.leading, 4)
            .fixedSize()
            .layoutValue(key: LimitTable.Cell.self, value: .reset)
        if let verdict = read?.verdict {
            let warns = read?.runsOut != nil
            Text(verdict)
                .font((warns ? Tokens.Typography.warning : Tokens.Typography.captionFigures).font)
                .foregroundStyle(warns ? .primary : .secondary)
                .layoutValue(key: LimitTable.Cell.self, value: .verdict)
        }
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

/// The word after a percent, which says which way the number counts. It keeps its room when there is no number.
private struct UsedWord: View {
    let shows: Bool

    var body: some View {
        Text("used")
            .font(Tokens.Typography.body.font)
            .foregroundStyle(.secondary)
            .fixedSize()
            .padding(.leading, 4)
            .opacity(shows ? 1 : 0)
    }
}

/// A limit on a card of one line: its bar and the percent used, which says "used" as a row does, because the menu bar's
/// battery fills by what is left. A limit whose reset has passed is an empty bar, with no percent, because nothing has
/// been read of it since. A limit that is not the week has its name under its bar, as a subtitle, because room beside the
/// bar would come out of the account's name. The bar gives way upward, and the line stays as high as the rest.
struct LineGauge: View {
    let row: AccountNow.Row
    /// Which limit it is, from Kit, or none for the week.
    let word: String?
    /// "Session" is a little wider than its bar, and what stands before it is a note. It keeps this far clear of the note,
    /// so that "Back at Thu 14:52" and "Session" are not read as one sentence.
    private static let air = 5.0

    var body: some View {
        let percent: String? = if case .read(let read) = row.state { read.percent } else { nil }
        HStack(spacing: 0) {
            VStack(alignment: .trailing, spacing: 1) {
                LevelBar(row)
                    .frame(width: Tokens.Panel.shortestBar, height: Tokens.Panel.barHeight)
                if let word {
                    Text(word)
                        .font(Tokens.Typography.lineWord.font)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: Tokens.Panel.nameColumn)
                        .fixedSize()
                }
            }
            .offset(y: word == nil ? 0 : 1)
            .frame(height: Tokens.Panel.lineHeight)
            .padding(.leading, word == nil ? 0 : Self.air)
            Text(percent ?? "")
                .font(Tokens.Typography.figure.font)
                .contentTransition(.numericText())
                .frame(width: Tokens.Panel.linePercent, alignment: .trailing)
                .padding(.leading, 6)
            UsedWord(shows: percent != nil)
        }
        .accessibilityHidden(true)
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
