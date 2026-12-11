import Darwin
import Foundation
import QotaFolioModel

/// The link to the app's own `qota`: `~/.local/bin/qota`, where Claude Code's own installer puts `claude`.
/// The Claude Code plugin runs `qota usage` through it, and a person's terminal finds `qota` there.
///
/// The release app keeps it at every launch, so an app that was moved or replaced puts it right the next
/// time it starts. A development build and a lane keep none. The link never takes the place of what is not
/// QotaFolio's: a file, a folder, or a link to anything but a `qota` inside an app's bundle stays as it is.
/// A bundle on a read-only volume keeps no link: Gatekeeper's translocated mount and a disk image both go away.
/// Remove My Data removes the link by the same rule, and leaves what is not QotaFolio's.
public nonisolated enum CommandLink {
    public nonisolated enum Kept: Equatable, Sendable {
        case made
        case repointed
        case alreadyRight
        case notOurs
        case notRelease
        case readOnlyVolume
        case failed(errno: Int32)
    }

    public static func link(home: URL) -> URL {
        home.appending(path: ".local/bin/qota", directoryHint: .notDirectory)
    }

    /// Makes the link point at `app`'s `qota`, when `identity` is the release's.
    ///
    /// Idempotent, also when run twice at once.
    public static func keep(app: URL, identity: AppIdentity, home: URL) -> Kept {
        guard identity.bundleID == AppIdentity.productionBundleID else { return .notRelease }
        var volume = statfs()
        guard statfs(app.path, &volume) == 0 else { return .failed(errno: errno) }
        guard volume.f_flags & UInt32(MNT_RDONLY) == 0 else { return .readOnlyVolume }

        let link = link(home: home)
        let qota = app.standardizedFileURL.appending(path: "Contents/MacOS/qota").path
        let kept = settle(link, at: qota)
        // A first link that met something made since the look decides again on what is there now.
        return kept == .failed(errno: EEXIST) ? settle(link, at: qota) : kept
    }

    /// Removes the link when it is the release's and QotaFolio's, for Remove My Data. What is not QotaFolio's
    /// stays, and so do `~/.local` and `~/.local/bin`, where other programs live.
    ///
    /// - Returns: false only when a link of ours, or what is at the path, could not be read or would not go.
    public static func remove(identity: AppIdentity, home: URL) -> Bool {
        guard identity.bundleID == AppIdentity.productionBundleID else { return true }
        let link = link(home: home)
        switch found(at: link) {
        case .ours:
            return unlink(link.path) == 0 || errno == ENOENT
        case .unreadable:
            return false
        case .nothing, .notOurs:
            return true
        }
    }

    private static func settle(_ link: URL, at qota: String) -> Kept {
        switch found(at: link) {
        case .nothing:
            return attempt(.made) { () throws(Failure) in try make(link, at: qota) }
        case .ours(let destination) where destination == qota:
            return .alreadyRight
        case .ours:
            return attempt(.repointed) { () throws(Failure) in try repoint(link, at: qota) }
        case .notOurs:
            return .notOurs
        case .unreadable(let code):
            return .failed(errno: code)
        }
    }

    private enum Found {
        case nothing
        case ours(String)
        case notOurs
        case unreadable(Int32)
    }

    private static func found(at link: URL) -> Found {
        var status = stat()
        guard lstat(link.path, &status) == 0 else { return errno == ENOENT ? .nothing : .unreadable(errno) }
        guard status.st_mode & S_IFMT == S_IFLNK,
              let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)
        else { return .notOurs }
        let resolved = URL(filePath: destination, relativeTo: link.deletingLastPathComponent()).standardizedFileURL
        let tail = Array(resolved.pathComponents.suffix(4))
        guard tail.count == 4, tail[0].hasSuffix(".app"), tail[1...] == ["Contents", "MacOS", "qota"] else { return .notOurs }
        return .ours(resolved.path)
    }

    private static func attempt(_ done: Kept, _ step: () throws(Failure) -> Void) -> Kept {
        do throws(Failure) {
            try step()
            return done
        } catch {
            return .failed(errno: error.code)
        }
    }

    private struct Failure: Error { let code: Int32 }

    /// The first link, made at the path itself: `symlink` fails when anything has appeared there since the look.
    private static func make(_ link: URL, at qota: String) throws(Failure) {
        let folder = link.deletingLastPathComponent()
        for made in [folder.deletingLastPathComponent(), folder] {
            guard mkdir(made.path, 0o755) == 0 || errno == EEXIST else { throw Failure(code: errno) }
        }
        guard symlink(qota, link.path) == 0 else { throw Failure(code: errno) }
    }

    /// A link of ours pointed at this app, atomically: a new link beside the old, renamed over it.
    private static func repoint(_ link: URL, at qota: String) throws(Failure) {
        let fresh = link.deletingLastPathComponent().appending(path: ".qota.\(UUID().uuidString)").path
        guard symlink(qota, fresh) == 0 else { throw Failure(code: errno) }
        guard rename(fresh, link.path) == 0 else {
            let code = errno
            unlink(fresh)
            throw Failure(code: code)
        }
    }
}
