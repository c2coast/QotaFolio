import Foundation
import Kit

/// The sizes of the files that a layout names, as whoever asks for an estimate measures them: a file's bytes, and a folder's files with theirs, but for
/// the hidden ones. It asks the file system what is there and how large it is. It opens no file, so what is in one is never read, and one that
/// nobody may read is measured all the same.
struct FileSizes {
    var files = FileManager.default

    func found(at paths: some Sequence<String>) -> [String: NamedFiles.Found] {
        Dictionary(paths.map { ($0, found(at: $0)) }) { first, _ in first }
    }

    private func found(at path: String) -> NamedFiles.Found {
        // A path that leads to another place is measured there. One that leads round in a circle is not there.
        var real = path, steps = 0
        while let to = try? files.destinationOfSymbolicLink(atPath: real), steps < 32 {
            real = to.hasPrefix("/") ? to : (real as NSString).deletingLastPathComponent + "/" + to
            steps += 1
        }
        guard let one = try? files.attributesOfItem(atPath: real) else { return .missing }
        switch one[.type] as? FileAttributeType {
        case .typeRegular?: return .file(bytes: bytes(one))
        case .typeDirectory?:
            var under: [String: Int] = [:]
            add(real, as: path.hasSuffix("/") ? String(path.dropLast()) : path, to: &under)
            return .folder(under)
        default: return .missing
        }
    }

    /// The files under a folder, by their paths under the name that the layout gives it.
    private func add(_ folder: String, as named: String, to under: inout [String: Int]) {
        for name in (try? files.contentsOfDirectory(atPath: folder)) ?? [] where !name.hasPrefix(".") {
            guard let one = try? files.attributesOfItem(atPath: folder + "/" + name) else { continue }
            switch one[.type] as? FileAttributeType {
            case .typeRegular?: under[named + "/" + name] = bytes(one)
            case .typeDirectory?: add(folder + "/" + name, as: named + "/" + name, to: &under)
            default: continue
            }
        }
    }

    private func bytes(_ one: [FileAttributeKey: Any]) -> Int { (one[.size] as? NSNumber)?.intValue ?? 0 }
}
