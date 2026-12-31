import Kit

/// What a row of Settings' Accounts does with the answers of `AccountPresses`: it keeps why a press did nothing until the
/// next rename, sign-in or removal that does something or is refused, on any row, or until the person leaves the tab. The
/// dialogs that ask are closed by then, so the row is where the reason stands. `AccountPromptState` is what the panel does
/// with the same answers.
///
/// Each answer gives back what VoiceOver says of it, or nil when it says nothing.
nonisolated struct AccountRowAnswer: Equatable, Sendable {
    private var account: AccountID?
    private var reason: String?

    /// Why the last press on this account's row did nothing, or nil.
    func refusalReason(for id: AccountID) -> String? {
        account == id ? reason : nil
    }

    /// Takes the answer of a sign-in or a removal: why it did nothing, or nil.
    mutating func answered(_ refusal: String?, for id: AccountID) -> String? {
        (account, reason) = (refusal == nil ? nil : id, refusal)
        return refusal
    }

    /// Takes the answer of a rename. One that had nothing to do leaves an earlier refusal where it stands and says nothing,
    /// and one that is done is said, because the dialog closed over the row that shows it.
    mutating func renamed(_ answer: AccountPresses.Renaming, for id: AccountID) -> String? {
        switch answer {
        case .nothingToDo:
            return nil
        case .renamed(let name):
            _ = answered(nil, for: id)
            return AccountActionWords.renamed(to: name)
        case .refused(let refusal):
            return answered(refusal, for: id)
        }
    }

    /// The person left the tab.
    mutating func clear() { self = Self() }
}
