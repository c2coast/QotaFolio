import Observation
import QotaFolioCore

/// The things "Remove My Data" removes, so a step that did not go can be named.
///
/// Deleting the credentials is the one that matters and the one that cannot be undone.
/// The others are tidying: a file left behind, a preference left behind, a login-item
/// registration left behind, Claude Code's link, the Accessibility entry, the app itself. Each
/// is reported by name rather than folded into one word, because "something went wrong" tells
/// a user nothing they can act on. `UninstallPlaces` says which place each step covers.
public nonisolated enum UninstallStep: Hashable, Sendable, CaseIterable {
    case pollingStopped
    case credentialsDeleted
    case localFilesRemoved
    case openAtLoginUnregistered
    /// `~/.claude/skills/qotafolio`, when it is QotaFolio's, and Claude Code's empty data folder for the plugin.
    case claudeCodeDisconnected
    /// The app's entry under Privacy & Security, Accessibility.
    case accessibilityEntryRemoved
    /// The app's bundle, moved to the Trash.
    case appMovedToTrash
}

public nonisolated enum UninstallPresentationState: Equatable, Sendable {
    case idle
    case confirmation
    case removing
    /// The removal ran. `problems` is empty when every step went.
    case finished(problems: [UninstallStep])
}

@MainActor public protocol UninstallPresenting: AnyObject, Observable {
    var state: UninstallPresentationState { get }
    func requestConfirmation()
    func cancelConfirmation()
    func confirmRemoval()
    func showApplicationInFinder()
    func quitAfterRemoval()
}
