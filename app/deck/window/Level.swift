import ITerm2

/// Where the Deck sits among the windows, which the panel sets and nothing else sets.
public nonisolated enum DeckLevel: Equatable, Sendable {
    /// Over every ordinary window, because the Deck's window has the focus and nothing sits between them.
    case floating
    /// An ordinary window, ordered just above iTerm2's window `window`, so a window of another app that covers the
    /// terminal covers the Deck too.
    case normal(above: WindowNumber)

    /// Floating while iTerm2 is the active app, and nothing of iTerm2's covers the Deck. Normal, ordered just above
    /// the Deck's window, while another app is active, or while another iTerm2 window covers the Deck: a floating
    /// Deck would be drawn over that window.
    public static func of(itermIsActive: Bool, covered: Bool, window: WindowNumber) -> DeckLevel {
        itermIsActive && !covered ? .floating : .normal(above: window)
    }
}
