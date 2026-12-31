import Kit
import SwiftUI

/// Why a press did nothing, drawn where the press was made: a Reconnect on a card, and a rename, a Reconnect or a
/// removal on its row in Settings.
///
/// Its own accessibility element, outside a card's combined sentence, so VoiceOver reaches it
/// by ordinary navigation as well as hearing it announced at the moment of the press. It carries
/// no `lineLimit`: a sentence that needs two lines gets two lines, at any text size.
struct RefusalCaption: View {
    let reason: String

    var body: some View {
        Label(reason, systemImage: "exclamationmark.triangle.fill")
            .font(Tokens.Typography.body.font)
            .foregroundStyle(.primary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
