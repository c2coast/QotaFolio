import Foundation
import Testing

/// The place that makes the tests' folders and removes them. What it removes is held to hours written by hand.
@Suite("The scratch folder of a run")
struct ScratchTests {
    @Test("A sweep takes a run's folder of more than three hours ago, whole, and leaves a younger one and any other name")
    func sweeps() throws {
        let files = FileManager.default, folder = Scratch.place("sweep")
        for (name, hours) in [("qf-run.killed", 3.1), ("qf-run.at-work", 2.9), ("qf-scratch-of-a-person", 30)] {
            let inside = folder.appending(path: name)
            try files.createDirectory(at: inside.appending(path: "store"), withIntermediateDirectories: true)
            try Data("a page".utf8).write(to: inside.appending(path: "store/history.sqlite"))
            try files.setAttributes([.modificationDate: Date.now.addingTimeInterval(-hours * 3600)], ofItemAtPath: inside.path)
        }
        Scratch.sweep(folder)
        #expect(try files.contentsOfDirectory(atPath: folder.path).sorted() == ["qf-run.at-work", "qf-scratch-of-a-person"])
        #expect(files.fileExists(atPath: folder.appending(path: "qf-run.at-work/store/history.sqlite").path))
    }

    @Test("Each place is a path of its own in the run's folder, with nothing there, and short enough for a socket")
    func places() {
        let one = Scratch.place("apphealth"), other = Scratch.place("apphealth")
        #expect(one != other)
        #expect(one.deletingLastPathComponent().path == Scratch.run.path)
        #expect(!FileManager.default.fileExists(atPath: one.path))
        #expect(one.appending(path: "h.sock").path.utf8.count <= 103)
    }
}
