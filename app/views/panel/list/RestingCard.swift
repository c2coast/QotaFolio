/// Where a card rests in the panel's list, and what it rests as. When either changes, the list may have to scroll by itself, and
/// `scrolling(from:noCardIsOpen:)` says how. Where it scrolls to is `ListScroll`'s.
///
/// The list shows a card when it opens and when the density changes around it while it is open, on the card's own motion, and at
/// once when an arrow key brings the keyboard to it and when the cards are laid out for the first time or for a new visit of the
/// panel. A card that closes while the list is on its way to show it sends the list back. A poll that moves a card scrolls
/// nothing.
nonisolated struct RestingCard: Equatable, Sendable {
    let isOpen: Bool
    /// Whether the keyboard's ring is drawn round it.
    let hasRing: Bool
    let density: CardDensity
    let top: Double
    let bottom: Double

    enum Scrolling: Hashable, Sendable {
        /// The list shows the card, on the card's motion or in one step.
        case show(inOneStep: Bool)
        /// The list goes back to where it was before it set out to show the card.
        case turnBack
    }

    /// What the list does as this card comes to rest here from `before`, or nil when it stays. A card that was just made comes
    /// from where it is. `noCardIsOpen` tells a card that closes from one that closes because another opens, and that one is
    /// shown instead.
    func scrolling(from before: RestingCard, noCardIsOpen: Bool) -> Scrolling? {
        if isOpen, before == self { return .show(inOneStep: true) }
        if isOpen, !before.isOpen || before.density != density { return .show(inOneStep: false) }
        if before.isOpen, !isOpen, noCardIsOpen { return .turnBack }
        if hasRing, !before.hasRing { return .show(inOneStep: true) }
        return nil
    }
}
