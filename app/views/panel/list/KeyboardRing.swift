import Foundation

/// The ring round the card that has the keyboard: whether it is drawn, and what a key and the pointer do to it.
///
/// Focus lands on the first card when the panel opens, and the Mac's own rule is to draw nothing for it until the keyboard is
/// used. macOS draws no ring at all for a move by arrow key unless Full Keyboard Access is on, and a typist must see where Return
/// will land. So the list draws its own: the first arrow key shows it where the focus already is, the next ones move it, and the
/// pointer's return hides it again.
nonisolated struct KeyboardRing: Equatable, Sendable {
    private(set) var isShown = false
    /// Where the pointer lay when a key was last pressed. A list that scrolls or grows under a pointer lying still brings another
    /// card beneath it, and that is not the pointer's return.
    private var pointerAtKey: CGPoint?

    enum Arrow: Hashable, Sendable {
        case up, down, sideways
    }

    /// An arrow key, pressed on the card at `place` of `count`, counted from 0. Gives back the place that the focus goes to, or nil
    /// when it stays: while the ring was not drawn yet, at either end of the list, and for an arrow to the side.
    mutating func press(_ arrow: Arrow, at place: Int, of count: Int, pointer: CGPoint) -> Int? {
        let wasShown = isShown
        show(pointer: pointer)
        guard wasShown else { return nil }
        return switch arrow {
        case .down: place + 1 < count ? place + 1 : nil
        case .up: place > 0 ? place - 1 : nil
        case .sideways: nil
        }
    }

    /// Return or Space. Gives back whether the card takes the key, and then it opens or closes. With Control it does not:
    /// Control-Return is macOS's own key for the menu that a right-click opens.
    mutating func pressReturnOrSpace(withControl: Bool, pointer: CGPoint) -> Bool {
        guard !withControl else { return false }
        show(pointer: pointer)
        return true
    }

    /// The pointer is over a card that it was not over before.
    mutating func pointerEnters(at pointer: CGPoint) {
        if pointer != pointerAtKey { hide() }
    }

    mutating func hide() { isShown = false }

    private mutating func show(pointer: CGPoint) {
        (isShown, pointerAtKey) = (true, pointer)
    }
}
