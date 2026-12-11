import CoreGraphics
import Foundation

/// What the Deck's holder and its Decks ask of the Mac about the panes of iTerm2. The reader of panes answers it from
/// iTerm2's accessibility tree, and a test answers it by hand, so a rule that keeps a pane needs neither the tree nor
/// the permission.
///
/// The holder asks for the focused pane when a post says that a session's lead's pane has the focus, or at a session's
/// first agent, while its lead has said nothing of its focus, and a Deck on a pane reads it at its slow look. Each call
/// is a read and changes nothing. A call may wait on iTerm2, up to a quarter of a second, so a caller asks from off the
/// main actor.
public nonisolated protocol PaneSource: Sendable {
    /// The pane of iTerm2's process that has the focus now. It is `gone` when the focus is not in a pane, iTerm2 has
    /// none, or the app may not read iTerm2, and `unanswered` when iTerm2 did not answer in time.
    func focusedPane(processID: pid_t) -> PaneAnswer<PaneHandle>

    /// The pane as it is now. It is `gone` when the pane closed or is not on screen, as in a tab that is not selected,
    /// and `unanswered` when iTerm2 did not answer in time.
    func read(_ pane: PaneHandle) -> PaneAnswer<Pane>
}
