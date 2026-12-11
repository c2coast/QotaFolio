import Foundation

/// A screen that Claude Code drew, as the lines of its grid: one string for each row, the top row first. The files
/// are in `fixtures/`, and `tools/screens` makes them again.
enum Screen {
    static func lines(_ name: String) -> [String] {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "fixtures/\(name).txt")
        var lines = (try! String(contentsOf: file, encoding: .utf8)).components(separatedBy: "\n")
        lines.removeLast()
        return lines
    }
}
