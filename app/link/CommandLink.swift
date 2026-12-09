import Darwin
import Foundation
import QotaFolioModel

/// The link to the app's own `qota`: `~/.local/bin/qota`, where Claude Code's own installer puts `claude`.
/// The Claude Code plugin runs `qota usage` through it, and a person's terminal finds `qota` there.
///
/// The release app keeps it at every launch, so an app that was moved or replaced puts it right the next
/// time it starts. A development build and a lane keep none. The link never takes the place of what is not
/// QotaFolio's: a file, a folder, or a link to anything but a `qota` inside an app's bundle stays as it is.
/// A bundle on a read-only volume keeps no link and changes nothing: Gatekeeper runs a quarantined download
/// that was never moved from a randomized read-only mount, which goes away, and so does a disk image.
nonisolated enum CommandLink {
    nonisolated enum Kept: Equatable, Sendable {
        case made
        /// A link of QotaFolio's pointed at another place, or at nothing.
        case repointed
        case alreadyRight
        /// Something that is not QotaFolio's holds the place, and stays.
        case notOurs
        /// Only the release identity keeps the link.
        case notRelease
        /// The bundle sits on a read-only volume: translocated, or on a disk image.
        case readOnlyVolume
        case failed(errno: Int32)
    }

    static func link(home: URL) -> URL {
        home.appending(path: ".local/bin/qota", directoryHint: .notDirectory)
    }

    /// Makes the link point at `app`'s `qota`, when `identity` is the release's. Running it twice, or twice
    /// at once, ends in the same link.
    static func keep(app: URL, identity: AppIdentity, home: URL) -> Kept {
        guard identity.bundleID == AppIdentity.productionBundleID else { return .notRelease }
        var volume = statfs()
        guard statfs(app.path, &volume) == 0 else { return .failed(errno: errno) }
        guard volume.f_flags & UInt32(MNT_RDONLY) == 0 else { return .readOnlyVolume }

        let link = link(home: home)
        let qota = app.standardizedFileURL.appending(path: "Contents/MacOS/qota").path
        switch found(at: link) {
        case .nothing:
            return point(link, at: qota) ?? .made
        case .ours(let destination) where destination == qota:
            return .alreadyRight
        case .ours:
            return point(link, at: qota) ?? .repointed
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

    /// A new link beside the old, renamed over it, so the place never holds anything but a whole link. Nil
    /// when it is done.
    private static func point(_ link: URL, at qota: String) -> Kept? {
        let folder = link.deletingLastPathComponent()
        for made in [folder.deletingLastPathComponent(), folder] {
            guard mkdir(made.path, 0o755) == 0 || errno == EEXIST else { return .failed(errno: errno) }
        }
        let fresh = folder.appending(path: ".qota.\(UUID().uuidString)").path
        guard symlink(qota, fresh) == 0 else { return .failed(errno: errno) }
        guard rename(fresh, link.path) == 0 else {
            let code = errno
            unlink(fresh)
            return .failed(errno: code)
        }
        return nil
    }
}
