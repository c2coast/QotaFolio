import Kit
import SwiftUI

/// The question that the panel asks about one account, a new name or whether to remove it, in the place of the cards. It presses
/// `AccountPresses`, hands `AccountPromptState` the answer, and says it.
struct AccountQuestion: View {
    let prompt: AccountPrompt
    let account: Account
    let presses: AccountPresses

    /// The panel's prompt. `prompt` is what it asks, for an account that the panel shows.
    @Environment(AccountPromptState.self) private var accountPrompt

    var body: some View {
        question
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(AXIdentifiers.accountPrompt)
    }

    @ViewBuilder private var question: some View {
        switch prompt {
        case .rename:
            RenamePrompt(
                account: account,
                refusalReason: accountPrompt.refusalReason,
                save: { answer(presses.rename(account.id, to: $0).refusal) },
                cancel: { accountPrompt.clear() }
            )
            .id(account.id)
        case .remove:
            RemoveConfirmation(
                account: account,
                refusalReason: accountPrompt.refusalReason,
                remove: { answer(presses.remove(account.id)) },
                cancel: { accountPrompt.clear() }
            )
        }
    }

    /// Hands the question the answer to its button, and says it: the reason that now stands under it, or that the question is
    /// gone and the cards are back. A rename that is done is not said.
    ///
    /// The keyboard is not moved. The pressed button is still on screen and still what the person wants next, and it has the
    /// reason as its hint. The caption is no control, so a keyboard sent there would be at a dead end.
    private func answer(_ refusal: String?) {
        accountPrompt.answered(refusal)
        if let refusal { AccessibilityAnnouncer.announce(refusal) } else { AccessibilityAnnouncer.layoutChanged() }
    }
}
