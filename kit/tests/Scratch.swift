import Foundation

/// The one place where a Swift test or a Swift tool makes a temporary folder, and what removes it. Each test bundle and
/// tool that needs one compiles this file, as `project.yml` says, so every runner of the tests is covered.
///
/// All the folders of a process lie in one, `qf-run.<eight characters>`, in the Mac's temporary folder. That one goes when
/// the process ends, whatever its tests removed. A process that is killed leaves it, and the next process that makes one
/// begins by removing those that no one has changed for three hours. The checks have the same in `checks/scratch.mjs`
/// and the scripts in `tools/scratch.py`, with the same name and the same hours.
///
/// Why: until 31 December 2026 each test made a folder of its own and most left it there, 12 GB in a day, until the Mac's
/// disk was full.
enum Scratch {
    static let mark = "qf-run."
    static let hours = 3.0

    /// This process's folder.
    static let run: URL = {
        let temporary = FileManager.default.temporaryDirectory
        sweep(temporary)
        let made = temporary.appending(path: "\(mark)\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        do { try FileManager.default.createDirectory(at: made, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) } catch {
            fatalError("No scratch folder could be made: \(error)")
        }
        atexit { try? FileManager.default.removeItem(at: Scratch.run) }
        return made
    }()

    /// A path of the caller's own, where nothing is yet: the caller makes the folder or the file. The name is for a person
    /// who looks into the run's folder. It is short, because a socket's whole path holds at most 103 bytes and the run's
    /// folder takes 65 of them.
    static func place(_ name: String) -> URL {
        run.appending(path: "\(name)-\(UUID().uuidString.prefix(8))", directoryHint: .notDirectory)
    }

    /// Removes what stands directly in `folder`, has a run's name and was last changed more than three hours ago. It goes by
    /// age alone, because a younger one can be a run's that is at work.
    static func sweep(_ folder: URL) {
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(mark) {
            let left = folder.appending(path: name)
            guard let changed = (try? files.attributesOfItem(atPath: left.path))?[.modificationDate] as? Date,
                  Date.now.timeIntervalSince(changed) > hours * 3600 else { continue }
            try? files.removeItem(at: left)
        }
    }

    /// Lets a person or a script that stops a tool end it as its own end does, so that its folder goes then too. A test
    /// does not call it: its runner answers for the signals.
    static func goesWhenStopped() {
        stops.forEach { $0.resume() }
    }

    private static let stops = [SIGINT, SIGTERM, SIGHUP].map { stop in
        signal(stop, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: stop, queue: .global())
        source.setEventHandler { exit(128 + stop) }
        return source
    }
}
