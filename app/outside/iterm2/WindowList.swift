import CoreGraphics
import Foundation

/// The window list, and iTerm2's process in it. It chooses iTerm2's front window, and says whether a window is on
/// screen and whether another iTerm2 window covers the Deck.
public nonisolated struct WindowList: Equatable, Sendable {
    /// A window smaller than this is a strip or a helper, never a terminal window. A list from this Mac held four
    /// strips of 1920 by 30 and one window of 500 by 500 that was off screen.
    public static let smallestWindow = CGSize(width: 200, height: 100)

    public let records: [WindowRecord]
    /// iTerm2's process, which the app finds from its bundle identifier.
    public let owner: pid_t

    public init(_ records: [WindowRecord], owner: pid_t) {
        self.records = records
        self.owner = owner
    }

    /// A window that a person works in: iTerm2's, on an ordinary layer, on screen, seen, and not a strip.
    private func isTerminal(_ record: WindowRecord) -> Bool {
        record.owner == owner && record.layer == 0 && record.isOnScreen && record.alpha > 0
            && record.bounds.width >= Self.smallestWindow.width && record.bounds.height >= Self.smallestWindow.height
    }

    /// iTerm2's front window: the terminal window with the smallest order. Two with one order, which a list does
    /// not give, go to the smaller number, so the answer never depends on the array's order.
    public var front: WindowRecord? {
        records.filter(isTerminal).min { ($0.order, $0.number) < ($1.order, $1.number) }
    }

    /// Whether the window is on screen. A window that is minimized, hidden, on another Space or under another app's
    /// full screen has no record that says so, or one that says it is not on screen.
    public func isOnScreen(_ number: WindowNumber) -> Bool {
        records.contains { $0.number == number && $0.isOnScreen }
    }

    /// Whether another iTerm2 window lies in front of the window `number` and over `deck`, the Deck's frame with its
    /// origin at the bottom left. A window behind it, or beside the Deck, covers nothing. `primaryHeight` is the
    /// primary screen's, which turns each record's bounds into the Deck's kind of frame.
    public func covers(_ deck: CGRect, above number: WindowNumber, primaryHeight: Double) -> Bool {
        guard let own = records.first(where: { $0.number == number }) else { return false }
        return records.contains { other in
            guard other.number != number, isTerminal(other), other.order < own.order else { return false }
            let overlap = other.cocoaFrame(primaryHeight: primaryHeight).intersection(deck)
            return !overlap.isNull && overlap.width > 0 && overlap.height > 0
        }
    }
}
