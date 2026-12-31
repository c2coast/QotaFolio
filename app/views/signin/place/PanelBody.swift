/// Which of the panel's seven bodies is on screen.
///
/// One rule decides it: **a failure to read is never rendered as an empty or reassuring state.**
/// "We could not read your accounts" and "you have no accounts" are different sentences, and only
/// one of them can be true at a time.
nonisolated enum PanelBody: Equatable, Sendable {
    /// The recovery takeover. The account rows stay hidden behind it, whatever `accounts` holds.
    case catalogUnavailable
    case addFlow
    /// Nobody has read the list yet. It is not `noAccounts`, which would say that there are none.
    case loading
    /// The catalog answered and there really are no accounts.
    case noAccounts
    /// A rename or a removal is waiting for an answer about one account.
    ///
    /// It is a body, not an overlay, for the same reason `addFlow` is one: the panel opens no
    /// second window, so a question that needs an answer has to be the thing the panel shows.
    /// While it is on screen the cards and the footer are gone. The row about hidden batteries, when it shows, stands above it
    /// as above every body, and its button works.
    case accountPrompt
    /// The catalog answered, accounts exist, and every one of them is hidden.
    case noVisibleAccounts
    case accounts
}

/// The body the panel shows, for one catalog state, one sign-in and one prompt.
///
/// A sign-in that the panel has outranks everything, a list that cannot be read too. One that Settings has is not the
/// panel's to draw.
///
/// The prompt sits below `noAccounts` in the order deliberately. A question about one account,
/// asked of a list that turns out to hold none, is a question about nothing — so an empty list
/// outranks it and the prompt disappears with the row it was about.
nonisolated func panelBody(
    loadState: CatalogLoadState,
    signInPlace: SignInPlace?,
    hasAccountPrompt: Bool,
    accountCount: Int,
    visibleAccountCount: Int
) -> PanelBody {
    if signInPlace == .panel { return .addFlow }
    switch loadState {
    case .unreadable:
        // The row count is deliberately not consulted. A catalog that could not be read holds no
        // rows worth counting, and an empty list drawn here would be the app asserting the one
        // thing a failed read cannot assert.
        return .catalogUnavailable
    case .loading:
        return .loading
    case .missing, .loaded:
        if accountCount == 0 { return .noAccounts }
        if hasAccountPrompt { return .accountPrompt }
        return visibleAccountCount == 0 ? .noVisibleAccounts : .accounts
    }
}
