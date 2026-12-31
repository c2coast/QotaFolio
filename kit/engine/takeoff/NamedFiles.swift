import Foundation

/// The files a layout names, as whoever asks measured them: sizes and no contents. It turns them into tokens of context.
public struct NamedFiles: Sendable {
    public enum Found: Sendable, Equatable {
        case file(bytes: Int)
        /// The files under a folder, by their whole paths, with their bytes.
        case folder([String: Int])
        case missing
    }

    private let found: [String: Found]

    public init(_ found: [String: Found]) { self.found = found }

    /// Why a path is in no figure.
    enum Unmeasured: String { case missing = "not there", noText = "not text" }

    /// The tokens of these paths, each counted once, those that could not be measured, and whether any file could.
    func tokens(of paths: [String]) -> (tokens: Double, unmeasured: [(path: String, why: Unmeasured)], isAnyMeasured: Bool) {
        var bytes: [String: Int] = [:], unmeasured: [(path: String, why: Unmeasured)] = []
        for path in Set(paths).sorted() {
            switch found[path] {
            case .file(let size): bytes[path] = size
            case .folder(let files): bytes.merge(files) { first, _ in first }
            case .missing, nil: unmeasured.append((path, .missing))
            }
        }
        var tokens = 0.0, isAnyMeasured = false
        for (path, size) in bytes.sorted(by: { $0.key < $1.key }) {
            guard let one = Self.tokens(path, bytes: size) else { unmeasured.append((path, .noText)); continue }
            (tokens, isAnyMeasured) = (tokens + one, true)
        }
        return (tokens, unmeasured, isAnyMeasured)
    }

    func isMissing(_ path: String) -> Bool { found[path] == nil || found[path] == .missing }

    /// The files under `sources` that none of the `named` paths is, or holds as a folder, sorted.
    func files(under sources: [String], besides named: [String]) -> [String] {
        let named = Set(named.map { $0.hasSuffix("/") ? $0.dropLast() : $0[...] })
        return files(under: sources).filter { file in
            var path = file[...]
            while !named.contains(path) {
                guard let slash = path.lastIndex(of: "/") else { return true }
                path = path[..<slash]
            }
            return false
        }
    }

    /// The files under these paths, sorted.
    private func files(under paths: [String]) -> [String] {
        Set(paths.flatMap { path in
            switch found[path] {
            case .file: [path]
            case .folder(let files): Array(files.keys)
            case .missing, nil: [String]()
            }
        }).sorted()
    }

    /// A text's tokens are its bytes over four, which is high for text that is not Latin. A picture takes about 1,500
    /// whatever its bytes. Nil for a file that is neither, by its ending.
    private static func tokens(_ path: String, bytes: Int) -> Double? {
        let ending = path.split(separator: "/").last.map(String.init)?.split(separator: ".").dropFirst().last?.lowercased() ?? ""
        if pictures.contains(ending) { return 1500 }
        return noText.contains(ending) ? nil : Double(bytes) / 4
    }

    private static let pictures: Set = ["png", "jpg", "jpeg", "gif", "webp"]
    private static let noText: Set = [
        "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "epub",
        "zip", "gz", "tgz", "bz2", "xz", "zst", "7z", "rar", "tar", "dmg", "pkg", "iso", "jar",
        "mov", "mp4", "m4v", "avi", "mkv", "webm", "mp3", "m4a", "wav", "aiff", "flac", "ogg",
        "ttf", "otf", "ttc", "woff", "woff2", "heic", "tif", "tiff", "bmp", "ico", "icns", "psd", "sketch", "fig",
        "sqlite", "db", "bin", "exe", "dll", "dylib", "so", "a", "o", "class", "wasm", "pyc", "car",
    ]
}
