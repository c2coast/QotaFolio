import Kit
import Observation

/// Which account the panel is asking about, and what it is asking.
///
/// The panel asks inline, in its own window. A SwiftUI `.sheet` is a second `NSWindow`, and the
/// dismissal monitor classifies every click and keystroke inside one as an outside click — it
/// tears the panel down before the button can fire. A prompt that lives in the panel's own window
/// is reached by the same clicks the account rows are reached by.
public nonisolated enum AccountPrompt: Equatable, Sendable {
    case rename(AccountID)
    case remove(AccountID)

    public var accountID: AccountID {
        switch self {
        case .rename(let id), .remove(let id): id
        }
    }
}

/// The account a prompt is about, resolved against the rows on screen.
///
/// One derivation with two readers. `PanelContentView` uses it to decide the panel's body and
/// `AccountListView` uses it to decide what it draws; two derivations of the same question could
/// disagree, and a disagreement here draws a prompt inside a scrolling list with a footer under it.
/// A prompt whose account has left the list resolves to nil, so a row removed underneath it takes
/// its prompt with it rather than leaving a question about an account that is gone.
public nonisolated func promptedAccount(_ prompt: AccountPrompt?, in accounts: [Account]) -> Account? {
    guard let prompt else { return nil }
    return accounts.first { $0.id == prompt.accountID }
}

/// What the panel is asking about one account, and what it was told when a control did nothing —
/// for as long as the panel is on screen. It is what the panel does with the answers of
/// `AccountPresses`; `AccountRowAnswer` is what a row of Settings does with them. Neither speaks:
/// the view that was pressed says the sentence.
///
/// This is panel state, not view state, and the difference is load-bearing. The panel's hosting
/// controller is built once and never torn down, so a `@State` confirmation would still be there
/// the next time the user opened the panel — a destructive question they never asked, aimed at
/// whichever account happened to still match. `MenuBarPanelController` owns this object and clears
/// it whenever the panel leaves the screen, which is the same instant the user stops being able to
/// answer the question.
@MainActor @Observable public final class AccountPromptState {
    public private(set) var prompt: AccountPrompt?

    /// Why the question's button did nothing, or nil while nothing has been refused.
    public private(set) var refusalReason: String?

    /// The account whose Reconnect did nothing, and why. The account travels with the sentence, because many cards can be on
    /// screen and only one of them was pressed.
    private var reconnectRefusal: (account: AccountID, reason: String)?

    public init() {}

    public func ask(_ prompt: AccountPrompt) {
        self.prompt = prompt
        refusalReason = nil
    }

    /// Takes the answer to the question's button, Save or Remove: why it did nothing, or nil.
    ///
    /// A refused question stays open and says why. It is the only surface left that can, and closing it would report a change
    /// that never reached the device. Any other answer closes it, a name that was the same too. A refusal with no question on
    /// screen has nobody to tell, so it is dropped rather than kept for a later, unrelated question.
    public func answered(_ refusal: String?) {
        guard let refusal else { return clear() }
        guard prompt != nil else { return }
        refusalReason = refusal
    }

    /// Takes the answer to a card's Reconnect: why it did not start, or nil, which drops an earlier refusal.
    public func reconnectAnswered(_ refusal: String?, for accountID: AccountID) {
        reconnectRefusal = refusal.map { (accountID, $0) }
    }

    /// The sentence one account's card prints, or nil when that card has nothing to answer for.
    public func reconnectRefusalReason(for accountID: AccountID) -> String? {
        guard let reconnectRefusal, reconnectRefusal.account == accountID else { return nil }
        return reconnectRefusal.reason
    }

    public func clear() {
        prompt = nil
        refusalReason = nil
        reconnectRefusal = nil
    }
}
