import Foundation

/// Whether QotaFolio updates itself, as the updater says it. The updater makes the value from what it holds and the
/// time it is handed, and the Health list's line for updates says it in words. A build with no updater has no value
/// and no line, as an identity with no login item has no line for it.
///
/// - `automatic`: it looks for a new version every hour and installs what it finds with no question.
/// - `off`: the person switched "Update QotaFolio automatically" off, so it looks only when he asks.
/// - `readOnly`: this copy runs from a disk image or from the copy macOS makes of a downloaded app that was not
///   moved, so it cannot replace itself, and the updater refuses every look without a word. Moved to the
///   Applications folder and opened from there, it updates. It is said before `off`: no switch helps this copy.
/// - `failing`: the switch is on and the updater cannot look: it did not start, or its last look failed and none
///   has succeeded for more than a day. It carries the updater's own words for why, as they came.
public nonisolated enum Updating: Equatable, Sendable {
    case automatic
    case off
    case readOnly
    case failing(String)
}
