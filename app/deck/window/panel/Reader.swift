// The one reader of the system's window list. It turns what CGWindowListCopyWindowInfo gives into the records that
// iTerm2's rules read. It needs no permission: it reads the number, the owner, the layer, the bounds, the alpha and
// whether a window is on screen, and never the window's name, which would need Screen Recording.
import AppKit
import CoreGraphics
import Foundation
import ITerm2

public enum WindowReader {
    /// The windows on screen now, from the front. One read costs about 0.09 ms on this Mac.
    public static func onScreen() -> [WindowRecord] {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        return records(info ?? [])
    }

    /// The records of a list as the system gives it, from the front. A record's order is its place in the list. A
    /// record with no number, owner, layer or bounds is not a window the rules can read, and is left out; its place
    /// still counts. A record that does not say whether it is on screen is on screen, because the list is read with
    /// only the windows on screen. A record that does not give its alpha is seen.
    public static func records(_ info: [[String: Any]]) -> [WindowRecord] {
        info.enumerated().compactMap { order, entry in
            guard let number = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let owner = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  let bounds = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) })
            else { return nil }
            return WindowRecord(
                number: WindowNumber(number), owner: owner, layer: layer, bounds: bounds,
                alpha: (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1,
                isOnScreen: (entry[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? true,
                order: order)
        }
    }

    /// iTerm2's process, found by its bundle identifier, or nil when iTerm2 is not running.
    public static func iTerm2() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: ITerm2Identity.bundleID).first?.processIdentifier
    }

    /// Every window iTerm2 has now, on screen or not: a minimized window, one on another Space and one of a hidden
    /// app are here, and a closed one is not. None when iTerm2 does not run. One read costs about 1.1 ms on this Mac,
    /// so it is read when a Deck's window leaves the screen, not on a loop.
    public static func iTerm2Windows() -> Set<WindowNumber> {
        guard let owner = iTerm2() else { return [] }
        let info = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]]
        return Set(records(info ?? []).filter { $0.owner == owner }.map(\.number))
    }

    /// iTerm2's front window now, or nil when iTerm2 has no window on screen.
    public static func iTerm2Front() -> WindowRecord? {
        guard let owner = iTerm2() else { return nil }
        return WindowList(onScreen(), owner: owner).front
    }
}
