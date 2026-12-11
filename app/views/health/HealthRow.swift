import Graph
import Health
import Kit
import QotaFolioCore
import SwiftUI

/// One line of the Health list as a row: the part's name, what is true now, the words beside its step, and the step's
/// button. Settings shows each line's state as a glyph in front of it; the panel's first steps all wait, so they show
/// none. The glyph is ink, never a hue: colour in QotaFolio says only how much of a limit is left, and the state is
/// also said in words, aloud.
struct HealthRow: View {
    let line: HealthLine
    let showsState: Bool
    /// The prefix of the row's accessibility identifier, which `qfv` reads.
    let identifier: String
    let press: @MainActor () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if showsState {
                Image(systemName: glyph)
                    .font(Tokens.Typography.glyph.font)
                    .foregroundStyle(ink)
                    .frame(width: 18)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(Tokens.Typography.title.font)
                Text(line.says)
                    .font(Tokens.Typography.body.font)
                    .foregroundStyle(.secondary)
                if let words = line.step?.words {
                    Text(words)
                        .font(Tokens.Typography.caption.font)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(showsState ? "\(name), \(line.state.word)" : name)
            .accessibilityValue([line.says, line.step?.words].compactMap { $0 }.joined(separator: " "))
            .accessibilityIdentifier("\(identifier).\(line.id)")

            if let action = line.step?.action {
                Button(action.label, action: press)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minHeight: PanelMetrics.hitTarget)
                    .accessibilityIdentifier("\(identifier).\(line.id).step")
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// The part's name, with the account's, as the list's text writes it.
    private var name: String {
        line.subject.map { "\(line.title) · \($0)" } ?? line.title
    }

    private var glyph: String {
        switch line.state {
        case .ok: "checkmark.circle.fill"
        case .needsYou: "circle"
        case .off: "minus.circle"
        case .broken: "exclamationmark.triangle.fill"
        }
    }

    /// What waits or stopped is ink; what works or is off steps back.
    private var ink: HierarchicalShapeStyle {
        switch line.state {
        case .needsYou, .broken: .primary
        case .ok: .secondary
        case .off: .tertiary
        }
    }
}
