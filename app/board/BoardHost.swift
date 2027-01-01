import Darwin
import Foundation
import JavaScriptCore

/// What the board can reach of the Mac: the functions of `board/host.mjs`, by the same names, each answering at once. What
/// is not there, or may not be read, is null.
///
/// What a call may open is decided in `board/take/disk.mjs`. Two things hold here whatever the board asks: it reads no device
/// and no pipe, which would never end, and it writes and removes only in its own folder of the Mac's temporary folder.
nonisolated struct BoardHost {
    /// The folder of the app's resources that holds the board's files.
    let folder: URL
    /// What the app's store says of this person.
    let store: BoardStore

    /// The Mac's temporary folder of this person, and the one folder in it that the board keeps its pages in.
    private static let temporary = NSTemporaryDirectory()
    private static let kept = URL(filePath: temporary).appending(path: "qota-board").standardizedFileURL.path

    func functions(in context: JSContext) -> JSValue! {
        let stat: @convention(block) (String) -> Any = { Self.stat($0) }
        let list: @convention(block) (String) -> Any = { Self.entries(of: $0) as Any? ?? NSNull() }
        let read: @convention(block) (String) -> Any = { Self.text(at: $0) as Any? ?? NSNull() }
        let write: @convention(block) (String, String) -> Any = { Self.write($1, to: $0) as Any? ?? NSNull() }
        let remove: @convention(block) (String) -> Any = { path in
            if Self.isKept(path) { try? FileManager.default.removeItem(atPath: path) }
            return NSNull()
        }
        let git: @convention(block) (String, [String]) -> Any = { BoardGit.says(in: $0, $1) as Any? ?? NSNull() }
        let own: @convention(block) (String) -> Any = { [folder] in Self.text(at: folder.appending(path: $0).path) as Any? ?? NSNull() }
        let ownBytes: @convention(block) (String) -> Any = { [folder, unowned context] name in
            guard let data = FileManager.default.contents(atPath: folder.appending(path: name).path) else { return NSNull() }
            return Self.bytes(data, in: context)
        }
        let record: @convention(block) () -> Any = { [store] in store.record as Any? ?? NSNull() }
        let takes: @convention(block) ([String]) -> Any = { [store] in store.takes($0) as Any? ?? NSNull() }
        let play: @convention(block) (String, String) -> Any = { [folder, unowned context] script, options in
            do {
                return try BoardPlayer(folder: folder).play(script, options)
            } catch {
                context.exception = JSValue(newErrorFromMessage: "\(error)", in: context)
                return NSNull()
            }
        }
        let host: [String: Any] = [
            "home": NSHomeDirectory(), "cwd": FileManager.default.currentDirectoryPath, "temp": Self.temporary,
            "cores": ProcessInfo.processInfo.activeProcessorCount,
            "stat": stat, "list": list, "read": read, "write": write, "remove": remove, "git": git, "own": own, "ownBytes": ownBytes,
            "record": record, "takes": takes, "play": play,
        ]
        return JSValue(object: host, in: context)
    }

    /// What a path leads to, with its links followed: a file or a folder, its size, and its real path. macOS says EPERM for
    /// what it keeps from this program.
    private static func stat(_ path: String) -> Any {
        var facts = Darwin.stat()
        guard fstatat(AT_FDCWD, path, &facts, 0) == 0 else { return errno == EPERM || errno == EACCES ? ["refused": true] : NSNull() }
        let kind = facts.st_mode & S_IFMT
        guard kind == S_IFDIR || kind == S_IFREG else { return NSNull() }
        guard let real = realpath(path, nil) else { return NSNull() }
        defer { free(real) }
        return ["dir": kind == S_IFDIR, "size": Int(facts.st_size), "real": String(cString: real)] as [String: Any]
    }

    /// A file as text, with U+FFFD for what is not UTF-8, as Node reads it.
    static func text(at path: String) -> String? {
        var facts = Darwin.stat()
        guard fstatat(AT_FDCWD, path, &facts, 0) == 0, facts.st_mode & S_IFMT == S_IFREG else { return nil }
        return FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
    }

    /// A folder's entries in the order of their names' bytes, as Node gives them, each with its kind before its name: `/` a
    /// folder, `@` a link, `.` anything else.
    private static func entries(of path: String) -> [String]? {
        guard let folder = opendir(path) else { return nil }
        defer { closedir(folder) }
        var all: [(name: String, kind: String)] = []
        while let entry = readdir(folder) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) { String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self)) }
            guard name != ".", name != ".." else { continue }
            let kind = switch Int32(entry.pointee.d_type) {
            case DT_DIR: "/"
            case DT_LNK: "@"
            default: "."
            }
            all.append((name, kind))
        }
        return all.sorted { $0.name.utf8.lexicographicallyPrecedes($1.name.utf8) }.map { $0.kind + $0.name }
    }

    private static func isKept(_ path: String) -> Bool {
        URL(filePath: path).standardizedFileURL.path.hasPrefix(kept + "/")
    }

    /// Writes a page whole, in folders that only this person can open. Says what went wrong, or nothing.
    private static func write(_ text: String, to path: String) -> String? {
        guard isKept(path) else { return "\(path) is not in the board's own folder." }
        let file = URL(filePath: path)
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try Data(text.utf8).write(to: file, options: .atomic)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// The bytes as the engine's own array, copied once.
    private static func bytes(_ data: Data, in context: JSContext) -> JSValue {
        let copy = UnsafeMutableRawBufferPointer.allocate(byteCount: data.count, alignment: 1)
        data.copyBytes(to: copy)
        let array = JSObjectMakeTypedArrayWithBytesNoCopy(
            context.jsGlobalContextRef, kJSTypedArrayTypeUint8Array, copy.baseAddress, copy.count, { bytes, _ in bytes?.deallocate() }, nil, nil)
        return JSValue(jsValueRef: array, in: context)
    }
}
