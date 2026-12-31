import Foundation
import Kit
import Testing

/// How a tool that asks for an estimate measures the files that a layout names: by asking how large each is, and never by opening one.
@Suite("The sizes of named files")
struct FileSizesTests {
    /// A file system of its own, which writes down what it is asked. Its files are a ticket of 5,200 bytes, a folder of two with a hidden file and a folder in it, and a link to the ticket.
    final class StandIn: FileManager, @unchecked Sendable {
        var asked: Set<String> = [], opened: [String] = []
        private let sizes = ["/w/01.md": 5200, "/w/all/02.md": 90, "/w/all/.hidden": 7, "/w/all/deep/03.md": 0]
        private let folders = ["/w/all": ["02.md", ".hidden", "deep"], "/w/all/deep": ["03.md"]]

        override func attributesOfItem(atPath path: String) throws -> [FileAttributeKey: Any] {
            asked.insert("size of \(path)")
            if let size = sizes[path] { return [.type: FileAttributeType.typeRegular, .size: NSNumber(value: size)] }
            if folders[path] != nil { return [.type: FileAttributeType.typeDirectory] }
            throw CocoaError(.fileReadNoSuchFile)
        }

        override func contentsOfDirectory(atPath path: String) throws -> [String] {
            asked.insert("names in \(path)")
            return folders[path] ?? []
        }

        override func destinationOfSymbolicLink(atPath path: String) throws -> String {
            if path == "/w/link.md" { return "01.md" }
            throw CocoaError(.fileReadUnknown)
        }

        override func contents(atPath path: String) -> Data? { opened.append(path); return nil }
        override func isReadableFile(atPath path: String) -> Bool { opened.append(path); return false }
        override func contentsEqual(atPath one: String, andPath other: String) -> Bool { opened.append(one); return false }
        override func copyItem(atPath from: String, toPath to: String) throws { opened.append(from) }
    }

    @Test func `a named file is asked for its size and never opened`() {
        let files = StandIn()
        #expect(FileSizes(files: files).found(at: ["/w/01.md", "/w/all", "/w/link.md", "/w/gone.md"]) == [
            "/w/01.md": .file(bytes: 5200), "/w/all": .folder(["/w/all/02.md": 90, "/w/all/deep/03.md": 0]), "/w/link.md": .file(bytes: 5200), "/w/gone.md": .missing,
        ])
        #expect(files.asked == ["size of /w/01.md", "size of /w/all", "names in /w/all", "size of /w/all/02.md", "size of /w/all/deep", "names in /w/all/deep", "size of /w/all/deep/03.md", "size of /w/gone.md"])
        #expect(files.opened.isEmpty)
    }

    /// On the Mac's own file system, with files that nobody may read: one that was opened would have no size here.
    @Test func `a file that may not be read is measured`() throws {
        let folder = Scratch.place("sizes"), file = folder.appending(path: "ticket.md")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(repeating: 65, count: 4120).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        #expect(throws: (any Error).self) { try Data(contentsOf: file) }
        #expect(FileSizes().found(at: [folder.path, file.path]) == [folder.path: .folder([file.path: 4120]), file.path: .file(bytes: 4120)])
    }
}
