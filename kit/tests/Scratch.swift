import Foundation

/// The one place where a Swift test or a Swift tool makes a temporary folder, and what removes it. Each test bundle and
/// tool that needs one compiles this file, as `project.yml` says, so every runner of the tests is covered.
///
/// All the folders of a process lie in one, `qf-run.<eight letters>`, in the Mac's temporary folder. That one goes when
/// the process ends, with whatever is still in it. A process that is killed leaves it, and the next process that makes
/// one begins by removing those whose own date is more than a day old. That date changes only when something is added or
/// removed directly in the folder, and a Mac can sleep through a run, so the limit is a day, which no run of this project
/// lasts: `tools/scratch.py` says what was looked at. The checks have the same in `checks/scratch.mjs` and the scripts in
/// `tools/scratch.py`: the names begin alike and one pattern knows them all, the day is the same, and the scripts'
/// folders lie under `/tmp`. `checks/scratch-names.json` holds the three to the same names and the same day.
///
/// Why: until 31 December 2026 each test made a folder of its own and most left it there. With those of the checks and the
/// tools that was 12 GB in a day, until the Mac's disk was full.
enum Scratch {
    static let hours = 24.0
    /// No vowel and no digit, so that no word and no date is a run's name.
    static let letters = "BCDFGHJKLMNPQRSTVWXZ"

    /// Whether this whole name is one that this place or one of the other two gives. The first look is for speed: the Mac's
    /// temporary folder holds tens of thousands of names, and a test's build matches a pattern slowly.
    static func isRun(_ name: String) -> Bool {
        name.hasPrefix("qf-run.") && name.wholeMatch(of: #/qf-run\.(?:[a-z]+\.)?[BCDFGHJKLMNPQRSTVWXZ]{8}/#) != nil
    }

    /// This process's folder.
    static let run: URL = {
        let temporary = FileManager.default.temporaryDirectory
        sweep(temporary)
        let made = temporary.appending(path: "qf-run." + String((0..<8).map { _ in letters.randomElement()! }), directoryHint: .isDirectory)
        do { try FileManager.default.createDirectory(at: made, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) } catch {
            fatalError("No scratch folder could be made: \(error)")
        }
        atexit { try? FileManager.default.removeItem(at: Scratch.run) }
        return made
    }()

    /// A path of the caller's own, where nothing is yet: the caller makes the folder or the file. The name is for a person
    /// who looks into the run's folder. Give a short one: a socket's whole path holds at most 103 bytes, and the run's folder
    /// takes 65 of them.
    static func place(_ name: String) -> URL {
        run.appending(path: "\(name)-\(UUID().uuidString.prefix(8))", directoryHint: .notDirectory)
    }

    /// Removes each folder directly in `folder` whose whole name is a run's and whose own date is more than a day old, and
    /// never a file or a link. A younger one stays, because it can be a run's that is at work.
    static func sweep(_ folder: URL) {
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where isRun(name) {
            let left = folder.appending(path: name)
            // These are the link's own when the name is a link's.
            guard let its = try? files.attributesOfItem(atPath: left.path), its[.type] as? FileAttributeType == .typeDirectory,
                  let changed = its[.modificationDate] as? Date, Date.now.timeIntervalSince(changed) > hours * 3600 else { continue }
            try? files.removeItem(at: left)
        }
    }

    /// A tool calls this once as it starts. From then on a signal that asks it to stop, from a person or a script, ends it
    /// through `exit`, so its folder goes as it does at the tool's own end. A test does not call it: its runner answers for
    /// the signals.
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
