import Foundation
import Testing

/// The place that makes the tests' folders and removes them. What a sweep takes and leaves is held to the table that the
/// checks and the scripts are held to, `checks/scratch-names.json`, written by hand.
@Suite("The scratch folder of a run")
struct ScratchTests {
    private struct Table: Decodable { let goes, stays: Double, runs, others: [String] }

    private let table: Table
    private let files = FileManager.default

    init() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        table = try JSONDecoder().decode(Table.self, from: Data(contentsOf: root.appending(path: "checks/scratch-names.json")))
    }

    @Test("A sweep takes a run's folder of more than a day ago, whole, and leaves a younger one and a folder of any other name")
    func sweepsByNameAndDate() throws {
        let old = try left(table.runs + table.others, hours: table.goes), young = try left(table.runs, hours: table.stays)
        Scratch.sweep(old)
        Scratch.sweep(young)
        #expect(try names(old) == table.others.sorted())
        #expect(try names(young) == table.runs.sorted())
        for name in table.runs { #expect(files.fileExists(atPath: young.appending(path: "\(name)/store/history.sqlite").path)) }
    }

    @Test("A sweep leaves a file and a link that have a run's name, at any age, and what the link leads to")
    func sweepsFoldersOnly() throws {
        let folder = try left(["a-person's"], hours: 1000), file = folder.appending(path: table.runs[0]), link = folder.appending(path: table.runs[1])
        try Data("a log".utf8).write(to: file)
        try files.createSymbolicLink(at: link, withDestinationURL: folder.appending(path: "a-person's"))
        for path in [file, link] { age(path, hours: 1000) }
        Scratch.sweep(folder)
        #expect(try names(folder) == [table.runs[0], table.runs[1], "a-person's"].sorted())
        #expect(files.fileExists(atPath: folder.appending(path: "a-person's/store/history.sqlite").path))
    }

    @Test("Each place is a path of its own in the run's folder, with nothing there, and short enough for a socket")
    func places() {
        let one = Scratch.place("apphealth"), other = Scratch.place("apphealth")
        #expect(one != other)
        #expect(one.deletingLastPathComponent().path == Scratch.run.path)
        #expect(Scratch.isRun(Scratch.run.lastPathComponent))
        #expect(!FileManager.default.fileExists(atPath: one.path))
        #expect(one.appending(path: "h.sock").path.utf8.count <= 103)
    }

    /// A folder that holds folders of these names, each with a store in it, as runs left them so many hours ago.
    private func left(_ names: [String], hours: Double) throws -> URL {
        let folder = Scratch.place("sweep")
        for name in names {
            let inside = folder.appending(path: name)
            try files.createDirectory(at: inside.appending(path: "store"), withIntermediateDirectories: true)
            try Data("a page".utf8).write(to: inside.appending(path: "store/history.sqlite"))
            age(inside, hours: hours)
        }
        return folder
    }

    /// Sets the date of what stands at the path itself, a link's own too.
    private func age(_ path: URL, hours: Double) {
        let then = timeval(tv_sec: Int(Date.now.timeIntervalSince1970 - hours * 3600), tv_usec: 0)
        #expect(lutimes(path.path, [then, then]) == 0)
    }

    private func names(_ folder: URL) throws -> [String] { try files.contentsOfDirectory(atPath: folder.path).sorted() }
}
