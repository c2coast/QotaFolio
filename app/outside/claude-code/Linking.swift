import Darwin
import Foundation
import Kit

/// The doing of `ClaudeCodeLink`'s plan: it reads the world into a `Ground`, and makes, points or removes the one
/// link. Every call takes the app and the home folder it works on, so a test works in a folder of its own.
public extension ClaudeCodeLink {
    /// What a step did.
    enum Done: Equatable, Sendable {
        case made
        case pointedAgain
        case removed
        /// The plan said to leave the path as it is.
        case left
        case failed(errno: Int32)
    }

    /// The world as the plan reads it, for an app and a home folder.
    static func ground(app: URL, home: URL) -> Ground {
        var folder = stat()
        let claudeCode = stat(home.appending(path: ".claude").path, &folder) == 0 && folder.st_mode & S_IFMT == S_IFDIR
        var volume = statfs()
        // An app that cannot be read is no place to point at, as a read-only one is not.
        let readOnly = statfs(app.path, &volume) != 0 || volume.f_flags & UInt32(MNT_RDONLY) != 0
        return Ground(app: app.standardizedFileURL.path, claudeCode: claudeCode, found: found(at: link(home: home)), readOnly: readOnly)
    }

    /// Whether Claude Code has this app's plugin.
    static func connection(app: URL, home: URL) -> Connection {
        connection(on: ground(app: app, home: home))
    }

    /// Does the plan's step for an intent. Idempotent, also when run twice at once: a link made since the look is
    /// looked at again, once.
    static func apply(_ intent: Intent, app: URL, home: URL) -> Done {
        let done = attempt(intent, app: app, home: home)
        return done == .failed(errno: EEXIST) ? attempt(intent, app: app, home: home) : done
    }

    /// Removes the folder Claude Code made for the plugin's data, when it is empty.
    ///
    /// - Returns: false only when an empty folder, or what is at its path, would not go. A folder that holds a file
    ///   stays, and that is no failure: QotaFolio's plugin writes nothing there, so the file is another program's.
    static func removeData(home: URL) -> Bool {
        rmdir(data(home: home).path) == 0 || [ENOENT, ENOTEMPTY, EEXIST].contains(errno)
    }

    private static func attempt(_ intent: Intent, app: URL, home: URL) -> Done {
        let link = link(home: home)
        let plugin = plugin(app: app).path
        switch plan(intent, on: ground(app: app, home: home)) {
        case .leave:
            return .left
        case .make:
            let skills = link.deletingLastPathComponent()
            guard mkdir(skills.path, 0o755) == 0 || errno == EEXIST else { return .failed(errno: errno) }
            return symlink(plugin, link.path) == 0 ? .made : .failed(errno: errno)
        case .pointAgain:
            // A new link beside the old, renamed over it, so the path always names a link.
            let fresh = link.deletingLastPathComponent().appending(path: ".qotafolio.\(UUID().uuidString)").path
            guard symlink(plugin, fresh) == 0 else { return .failed(errno: errno) }
            guard rename(fresh, link.path) == 0 else {
                let code = errno
                unlink(fresh)
                return .failed(errno: code)
            }
            return .pointedAgain
        case .remove:
            return unlink(link.path) == 0 || errno == ENOENT ? .removed : .failed(errno: errno)
        }
    }

    private static func found(at link: URL) -> Found {
        var status = stat()
        guard lstat(link.path, &status) == 0 else { return errno == ENOENT ? .nothing : .notOurs }
        guard status.st_mode & S_IFMT == S_IFLNK,
              let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path),
              let app = app(ofDestination: destination, linkFolder: link.deletingLastPathComponent())
        else { return .notOurs }
        return .ours(app: app)
    }
}
