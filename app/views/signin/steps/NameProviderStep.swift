import Kit
import SwiftUI

/// The first step of adding an account: its name and its provider, what QotaFolio does with a sign-in, and Continue.
struct NameProviderStep: View {
    @Binding var name: String
    @Binding var provider: Provider
    /// Why the last Continue did not start a sign-in, or nil. The form comes back as he left it, so without a reason a press
    /// would seem to do nothing.
    let refusalReason: String?
    let continueAction: () -> Void
    let cancel: () -> Void

    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeading(words: SignInWords.addAccount)

            TextField(SignInWords.accountName, text: $name, prompt: Text("For example, Personal or Work"))
                .textFieldStyle(.roundedBorder)
                .focused($nameFocused)
                .accessibilityIdentifier(AXIdentifiers.authNameField)

            Picker("Provider", selection: $provider) {
                ForEach(Provider.all, id: \.self) { provider in
                    providerChoice(provider)
                        .tag(provider)
                }
            }
            .pickerStyle(.radioGroup)
            .accessibilityIdentifier(AXIdentifiers.authProvider)

            PreConnectDisclosure()

            // The slot is always here, whether or not it has anything to say: a caption that
            // appeared out of nothing would move the button under it and grow the glass around it,
            // for a sentence the person has already read.
            Label(refusalReason ?? " ", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(refusalReason == nil ? 0 : 1)
                .accessibilityHidden(refusalReason == nil)
                .accessibilityIdentifier(AXIdentifiers.authError)

            HStack {
                CancelButton(cancel: cancel)

                Spacer()

                Button("Continue", action: continueAction)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    // The reason again, on the button that VoiceOver stands on after the press, so that he can hear it once more.
                    .help(refusalReason ?? "")
                    .accessibilityHint(refusalReason ?? "")
                    .accessibilityIdentifier(AXIdentifiers.authContinue)
            }
        }
        .onAppear { nameFocused = true }
    }

    /// The provider's own mark beside its name, the way the cards carry it.
    private func providerChoice(_ provider: Provider) -> some View {
        HStack(spacing: 8) {
            ProviderMark(provider: provider)
                .frame(width: 18, height: 18)
            Text(provider.name)
        }
        .frame(minHeight: 24)
    }
}
