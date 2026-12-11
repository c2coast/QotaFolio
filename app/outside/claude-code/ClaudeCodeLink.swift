import Foundation
import Kit

/// Connect Claude Code: one link, `~/.claude/skills/qotafolio`, to the plugin inside this app's own bundle,
/// `Contents/Resources/Plugin`. Claude Code loads a plugin folder in its skills folder as `qotafolio@skills-dir`, with
/// no install, no marketplace and no line in its settings. When the bundle is replaced by a newer one, open sessions
/// load the new plugin by themselves and new sessions load it at their start, so nothing else follows an update.
///
/// This file is the plan, and it is pure: from the app's path, whether Claude Code's folder is there, and what is at
/// the link's path, to one step. `Linking.swift` reads the world into a `Ground` and does the step.
///
/// - A press of Connect makes the link, and makes `~/.claude/skills` when it is missing. Claude Code's own folder,
///   `~/.claude`, it never makes: without it there is no Claude Code to connect.
/// - Each launch points a link of QotaFolio's at this app again, so a moved or replaced app stays connected. It makes
///   no link where there is none: a link is made only at a person's press.
/// - Uninstall removes a link of QotaFolio's, wherever it points.
/// - A link of QotaFolio's is one into a QotaFolio bundle's plugin: its destination ends in
///   `<name>.app/Contents/Resources/Plugin`. A file, a folder, or a link to anything else is not QotaFolio's, and every
///   step leaves it alone.
/// - An app on a read-only volume makes and points no link: macOS runs a downloaded app that has not been moved from a
///   translocated copy on a read-only mount, and a disk image is read-only too. Both go away.
///
/// The app never runs `claude`, knows no profile and writes no line into Claude Code's settings. Whose home folder
/// holds the link is the launch's to say: the release's is the person's own, and a development build's or a lane's is
/// a scratch folder its launch names, or none.
public nonisolated enum ClaudeCodeLink {
    /// The link's path in a home folder.
    public static func link(home: URL) -> URL {
        home.appending(path: ".claude/skills/qotafolio", directoryHint: .notDirectory)
    }

    /// The folder Claude Code makes for the plugin's data when it loads the link. QotaFolio's plugin writes nothing
    /// into it, so Uninstall removes it when it is empty and leaves what another program put there.
    public static func data(home: URL) -> URL {
        home.appending(path: ".claude/plugins/data/qotafolio-skills-dir", directoryHint: .isDirectory)
    }

    /// The plugin inside an app's bundle: the link's destination.
    public static func plugin(app: URL) -> URL {
        app.standardizedFileURL.appending(path: pluginInBundle, directoryHint: .isDirectory)
    }

    static let pluginInBundle = "Contents/Resources/Plugin"

    /// Why the app looks at the link.
    public enum Intent: Sendable {
        /// A person pressed Connect.
        case connect
        /// The app launched.
        case keep
        /// Uninstall.
        case remove
    }

    /// What is at the link's path.
    public enum Found: Equatable, Sendable {
        case nothing
        /// A link of QotaFolio's, into the bundle at this path. The bundle may be gone.
        case ours(app: String)
        /// A file, a folder, or a link to anything but a QotaFolio bundle's plugin.
        case notOurs
    }

    /// The world the plan reads, as values.
    public struct Ground: Equatable, Sendable {
        /// This app's bundle, standardized.
        public var app: String
        /// Whether Claude Code's folder, `~/.claude`, is there.
        public var claudeCode: Bool
        public var found: Found
        /// Whether this app runs from a read-only volume: a translocated copy, or a disk image.
        public var readOnly: Bool

        public init(app: String, claudeCode: Bool, found: Found, readOnly: Bool) {
            (self.app, self.claudeCode, self.found, self.readOnly) = (app, claudeCode, found, readOnly)
        }
    }

    /// What to do at the link's path.
    public enum Step: Equatable, Sendable {
        case make
        case pointAgain
        case remove
        case leave
    }

    /// The one step for an intent on a ground.
    public static func plan(_ intent: Intent, on ground: Ground) -> Step {
        switch (intent, ground.found) {
        case (.remove, .ours):
            return .remove
        case (.remove, _):
            return .leave
        case (_, _) where ground.readOnly:
            return .leave
        case (_, .ours(let app)) where app != ground.app:
            return .pointAgain
        case (.connect, .nothing) where ground.claudeCode:
            return .make
        default:
            return .leave
        }
    }

    /// Whether Claude Code has this app's plugin, on a ground.
    /// A press that would make or point the link on a read-only volume does nothing, so the connection says so first.
    public static func connection(on ground: Ground) -> Connection {
        switch ground.found {
        case .nothing:
            return !ground.claudeCode ? .noClaudeCode : ground.readOnly ? .readOnly : .notConnected
        case .ours(let app):
            return app == ground.app ? .connected : ground.readOnly ? .readOnly : .elsewhere(app)
        case .notOurs:
            return .taken
        }
    }

    /// The app a link's destination is the plugin of, when the destination is a QotaFolio bundle's plugin. A relative
    /// destination is read against the link's folder.
    static func app(ofDestination destination: String, linkFolder: URL) -> String? {
        let resolved = URL(filePath: destination, relativeTo: linkFolder).standardizedFileURL
        let tail = Array(resolved.pathComponents.suffix(4))
        guard tail.count == 4, tail[0].hasSuffix(".app"), tail[1...] == ["Contents", "Resources", "Plugin"] else { return nil }
        return resolved.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
    }
}
