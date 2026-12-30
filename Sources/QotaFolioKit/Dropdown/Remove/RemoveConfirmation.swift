import Kit
import SwiftUI

/// Confirming an account removal, inline in the panel's own window.
///
/// A SwiftUI `.sheet` is a second `NSWindow`. The panel's dismissal monitor classifies the click
/// on Remove and the click on Cancel inside one as clicks outside the panel, and tears the panel
/// down before either button completes its mouse-down/mouse-up pair.
public struct RemoveConfirmation: View {
    public let account: Account
    /// Why the last Remove did nothing. The prompt stays open on a refusal: closing it would
    /// report a removal that never happened.
    public let refusalReason: String?
    public let remove: () -> Void
    public let cancel: () -> Void

    public init(
        account: Account,
        refusalReason: String?,
        remove: @escaping () -> Void,
        cancel: @escaping () -> Void
    ) {
        self.account = account
        self.refusalReason = refusalReason
        self.remove = remove
        self.cancel = cancel
    }

    /// The question and what a removal does, in the words Settings asks it with too.
    static func question(_ account: Account) -> String {
        "Remove \(account.name)?"
    }

    static let promise = "Its saved sign-in and its usage history will be deleted from this Mac. Adding the account again does not bring the history back. Where the provider allows it, QotaFolio also ends the permission it created for itself. Your account is not touched and no other app is signed out."

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Self.question(account))
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            Text(Self.promise)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            AccountPromptCaption(
                refusalReason: refusalReason,
                blockedReason: nil,
                validationReason: nil
            )

            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                    .frame(minHeight: PanelMetrics.hitTarget)
                    .accessibilityIdentifier(AXIdentifiers.removeCancel)

                // Return does nothing here: an action that cannot be taken back is never the default.
                Button("Remove", role: .destructive, action: remove)
                    // Prominent because it is what the user came for, and red because it destroys
                    // something: in the blue of Save, the prominent button of the rename question, it
                    // would be pressed by reflex.
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .frame(minHeight: PanelMetrics.hitTarget)
                    // The sentence, on the element VoiceOver is still focused on after the press.
                    // The refusal is announced once, at the moment of the press. This is how the user
                    // hears it again — on the button itself — instead of having to go and find the
                    // caption. A caption a VoiceOver user has to go looking for is half an answer.
                    .help(refusalReason ?? "")
                    .accessibilityHint(refusalReason ?? "")
                    .accessibilityIdentifier(AXIdentifiers.removeConfirm)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
