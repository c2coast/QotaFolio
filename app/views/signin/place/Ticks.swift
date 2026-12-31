import Foundation

/// When a countdown of a sign-in is drawn again: once a second from `start`, and no more once it is over. A countdown that
/// went on would wake the app every second for as long as its step stayed open.
///
/// SwiftUI does not draw the last date of such a list: the last date only ends the one before it. So each goes one date past
/// the one that draws the countdown as over. The dates are worked out as they are read.
nonisolated enum Ticks {
    /// A code's, up to the first second at which it has expired. A code that has expired already is drawn once.
    static func ofCode(from start: Date, until expiry: Date) -> UnfoldFirstSequence<Date> {
        var drewExpired = false
        return sequence(first: start) { previous in
            guard !drewExpired else { return nil }
            drewExpired = previous >= expiry
            return previous.addingTimeInterval(1)
        }
    }

    /// The wait's before a sign-in may be tried again, up to the second that gives the button back.
    static func ofWait(from start: Date, seconds: Int64) -> UnfoldFirstSequence<Date> {
        var remaining = seconds + 1
        return sequence(first: start) { previous in
            guard remaining > 0 else { return nil }
            remaining -= 1
            return previous.addingTimeInterval(1)
        }
    }
}
