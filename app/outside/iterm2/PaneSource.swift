import CoreGraphics
import Foundation

/// What the Deck's holder asks of the Mac about the panes of iTerm2. The reader of panes answers it from iTerm2's
/// accessibility tree, and a test answers it by hand, so a rule that keeps a pane needs neither the tree nor the
/// permission.
///
/// Each call is a read and changes nothing. A call may wait on iTerm2, up to a quarter of a second, so a caller
/// asks from off the main actor.
public nonisolated protocol PaneSource: Sendable {
    /// The pane of iTerm2's process that has the focus now, or nothing when the focus is not in a pane, iTerm2 has
    /// none, or the app may not read iTerm2.
    func focusedPane(processID: pid_t) -> PaneHandle?

    /// The pane as it is now, or nothing when it is gone or is not on screen.
    func read(_ pane: PaneHandle) -> Pane?

    /// The pane's bounds alone, which cost less than a whole read: for the frames of a drag. Nothing when the pane
    /// is gone.
    func bounds(of pane: PaneHandle) -> CGRect?
}
