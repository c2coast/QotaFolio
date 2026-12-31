import SwiftUI

/// The space for one sentence under a question or a form. The panel's rename question, its remove question and the form that begins
/// a sign-in have it, in the panel and in the sheet on Settings.
///
/// It is always there and always two lines high, whether or not it holds a sentence. A sentence that came out of nothing would move
/// the buttons under it and grow the glass around it, in the rename question on every letter typed.
struct SentenceSlot: View {
    let holds: SlotSentence
    let identifier: String

    var body: some View {
        Label(holds.words, systemImage: holds.sign)
            .font(.caption)
            .foregroundStyle(holds.ink == .primary ? HierarchicalShapeStyle.primary : .secondary)
            .lineLimit(2, reservesSpace: true)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(holds.isThere ? 1 : 0)
            .accessibilityHidden(!holds.isThere)
            .accessibilityIdentifier(identifier)
    }
}

/// What the slot holds. Two sentences can want it, and the first outranks the second: why the last press did nothing, with a warning
/// sign, and what the field still lacks, with a pencil and in a quieter ink. So a name that was refused and then emptied still says
/// why it was refused.
nonisolated struct SlotSentence: Hashable, Sendable {
    enum Ink: Hashable, Sendable { case primary, secondary }

    let words: String
    let sign: String
    let ink: Ink
    /// Whether there is a sentence. Without one the slot is drawn clear, and VoiceOver does not meet it.
    let isThere: Bool

    init(refusal: String?, lacks: String? = nil) {
        // A space and not an empty text: `Label` drops an empty title, and the two lines with it.
        words = refusal ?? lacks ?? " "
        sign = refusal == nil ? "pencil" : "exclamationmark.triangle.fill"
        ink = refusal == nil ? .secondary : .primary
        isThere = refusal != nil || lacks != nil
    }
}
