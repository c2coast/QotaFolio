/// When the Deck's page is pushed the newest cards. Only the newest value is pushed, so a value that a newer one
/// replaced before its turn is never pushed. One push is in flight at a time, so pushes never queue. Nothing is
/// pushed while the Deck is hidden, because a page that is off screen gets no frames and slows its timers. When the
/// Deck shows again, the newest value goes first.
///
/// The caller offers each new value, tells it whether the Deck shows, and asks for the next push on the display link
/// or the slow timer. It says when a push has returned, and when the page was loaded again.
public nonisolated struct Push<Value: Sendable>: Sendable {
    private var newest: Value?
    private var waiting: Value?
    private var shown = false
    private var inFlight = false

    public init() {}

    /// The cards changed.
    public mutating func offer(_ value: Value) {
        newest = value
        waiting = value
    }

    /// The Deck shows, or hides. Showing again after a hide makes the newest value due.
    public mutating func deck(shown now: Bool) {
        if now, !shown { waiting = newest }
        shown = now
    }

    /// Whether a value waits to be pushed while the Deck shows, so the caller keeps asking on each frame. It stays true
    /// while a push is in flight and a newer value waits for its turn.
    public var wantsFrame: Bool { shown && waiting != nil }

    /// The value to push now, if one is due: the Deck shows, no push is in flight, and a value waits. The caller
    /// pushes it, and calls `returned` when the push comes back.
    public mutating func next() -> Value? {
        guard shown, !inFlight, let value = waiting else { return nil }
        waiting = nil
        inFlight = true
        return value
    }

    /// The push that was in flight came back.
    public mutating func returned() {
        inFlight = false
    }

    /// The page's process ended and the page was loaded again: no push is in flight, and the newest value is due.
    public mutating func pageReloaded() {
        inFlight = false
        waiting = newest
    }
}
