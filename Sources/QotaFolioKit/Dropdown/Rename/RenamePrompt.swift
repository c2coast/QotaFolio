import Kit
import SwiftUI

/// Renaming an account, inline in the panel's own window.
///
/// A SwiftUI `.sheet` is its own `NSWindow`, so the panel's dismissal monitor reads every
/// keystroke in the field as a click outside the panel and tears the panel down before the
/// character arrives. The name says prompt because the panel opens no second window.
public struct RenamePrompt: View {
    public let account: Account
    /// Why the last Save did nothing. The prompt stays open on a refusal: it is the one surface
    /// that can still say why, and closing it would report a rename that never happened.
    public let refusalReason: String?
    public let save: (String) -> Void
    public let cancel: () -> Void

    @State private var name: String
    @FocusState private var nameFocused: Bool

    public init(
        account: Account,
        refusalReason: String?,
        save: @escaping (String) -> Void,
        cancel: @escaping () -> Void
    ) {
        self.account = account
        self.refusalReason = refusalReason
        self.save = save
        self.cancel = cancel
        self._name = State(initialValue: account.name)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(AccountActionWords.Panel.rename)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            TextField(SignInWords.accountName, text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($nameFocused)
                .accessibilityIdentifier(AXIdentifiers.renameField)

            AccountPromptCaption(
                refusalReason: refusalReason,
                validationReason: trimmedName.isEmpty
                    ? "Enter an account name."
                    : nil
            )

            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                    .frame(minHeight: PanelMetrics.hitTarget)
                    .accessibilityIdentifier(AXIdentifiers.renameCancel)

                Button("Save", action: { save(trimmedName) })
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: PanelMetrics.hitTarget)
                    .disabled(trimmedName.isEmpty)
                    // The sentence sits on the element VoiceOver is still focused on after the press,
                    // so the answer announced at the press can be heard again without going looking
                    // for the caption.
                    .help(refusalReason ?? "")
                    .accessibilityHint(refusalReason ?? "")
                    .accessibilityIdentifier(AXIdentifiers.renameSave)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { nameFocused = true }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
