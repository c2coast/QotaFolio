import SwiftUI

/// A step on which QotaFolio works and the person waits: a sign-in that starts, finishes or is being saved. The last has no
/// Cancel, because a sign-in that is being saved is not stopped.
struct AuthProgressStep: View {
    let providerName: String
    let sentence: String
    let cancel: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            StepHeading(words: SignInWords.signIn(to: providerName))

            HStack(spacing: 12) {
                if reduceMotion {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(Color.accentColor)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(sentence)
                    .font(.body)
            }
            .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)

            if let cancel {
                CancelButton(cancel: cancel)
            }
        }
    }
}
