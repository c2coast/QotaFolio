import Foundation

// iTerm2, as the Deck's window needs to know it. What is pure here is all of it: iTerm2's identity, a record of
// the system's window list as a value, and the rules that read a list of such records. This folder imports
// Foundation and CoreGraphics, for its geometry alone. It reads no clock and no Mac, and it opens no window.
//
// Reading the real list, with CGWindowListCopyWindowInfo, and finding iTerm2's process, with NSRunningApplication,
// is the app's. The app turns what it reads into `WindowRecord`s and asks the rules here what they say. The
// rules are tested on lists written by hand and on the sizes of a list the Mac gave.

/// What names iTerm2. Never its name in a window's record: that is "iTerm2" or "iTerm", and the record gives no
/// name at all without Screen Recording. The bundle identifier is the same in every build.
public nonisolated enum ITerm2Identity {
    public static let bundleID = "com.googlecode.iterm2"

    /// Whether a bundle identifier, such as the active app's, is iTerm2's.
    public static func isITerm2(_ bundleID: String?) -> Bool {
        bundleID == Self.bundleID
    }
}

/// The number the window server gives a window, `kCGWindowNumber`. It names a window while the window lives, and
/// it does not survive a restart of iTerm2.
public nonisolated struct WindowNumber: Hashable, Sendable, Comparable {
    public let rawValue: UInt32

    public init(_ rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static func < (lhs: WindowNumber, rhs: WindowNumber) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
