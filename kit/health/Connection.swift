import Foundation

/// Whether Claude Code has QotaFolio's plugin: what is at the path of the link `~/.claude/skills/qotafolio`,
/// read against the app that asks.
///
/// - `connected`: the link is there and points at the plugin inside this app's bundle.
/// - `notConnected`: Claude Code's folder is there, and nothing is at the link's path.
/// - `noClaudeCode`: this Mac has no Claude Code folder, so there is nothing to connect.
/// - `elsewhere`: a link of QotaFolio's is there and points at another copy of the app, at this path. The app
///   points it at itself again at its next launch.
/// - `taken`: something that is not QotaFolio's is at the link's path. The app leaves it alone.
public nonisolated enum Connection: Equatable, Sendable {
    case connected
    case notConnected
    case noClaudeCode
    case elsewhere(String)
    case taken
}
