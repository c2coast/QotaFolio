import Foundation

/// The Mac's own git, where it has one.
///
/// `/usr/bin/git` is on every Mac and is no git: it is a door to Apple's command line tools, and where those are not
/// installed it opens a window that offers to install them. So it is never started. The git behind it is looked for where
/// Apple puts it, by its file, and a git that the person installed otherwise is found in the folders of `PATH`.
///
/// The repository can be a stranger's, and its settings can name programs for git to start. The board's words switch off the
/// two that its questions would reach (`board/take/disk.mjs`), and the environment here lets git reach no server.
nonisolated enum BoardGit {
    private static let path: String? = {
        let chosen = try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link")
        let apples = [chosen, "/Library/Developer/CommandLineTools", "/Applications/Xcode.app/Contents/Developer"].compactMap { $0 }.map { $0 + "/usr/bin" }
        // A folder of PATH that is no whole path, such as ".", would find a program in the folder that the command runs in.
        let named = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        let folders = named.flatMap { $0 == "/usr/bin" ? apples : [$0] } + apples + ["/opt/homebrew/bin", "/usr/local/bin"]
        return folders.map { $0 + "/git" }.first {
            FileManager.default.isExecutableFile(atPath: $0) && URL(filePath: $0).resolvingSymlinksInPath().path != "/usr/bin/git"
        }
    }()

    /// What git prints in a folder. Nil when it fails, when it takes more than 20 seconds, and when this Mac has none. It ends
    /// with 1 where it looked and found nothing.
    static func says(in root: String, _ words: [String]) -> String? {
        guard let path else { return nil }
        let git = Process(), out = Pipe()
        git.executableURL = URL(filePath: path)
        git.arguments = ["-C", root] + words
        // A GIT_ variable of the caller could turn these questions to another repository.
        git.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
            .merging(["GIT_ALLOW_PROTOCOL": "none", "GIT_NO_LAZY_FETCH": "1", "GIT_OPTIONAL_LOCKS": "0"]) { $1 }
        git.standardInput = FileHandle.nullDevice
        git.standardOutput = out
        git.standardError = FileHandle.nullDevice
        guard let said = git.output(from: out, within: 20), git.terminationReason == .exit, git.terminationStatus <= 1 else { return nil }
        return String(decoding: said, as: UTF8.self)
    }
}

extension Process {
    /// Starts the program, hands it `input`, and gives what it wrote to `out` once it has ended. Nil when it cannot start. A
    /// program that is still at work after so many seconds is ended.
    nonisolated func output(from out: Pipe, within seconds: Double, handing input: (Pipe, Data)? = nil) -> Data? {
        do { try run() } catch { return nil }
        let late = DispatchWorkItem { [processIdentifier] in kill(processIdentifier, SIGKILL) }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: late)
        if let (pipe, data) = input {
            // A program that ended early leaves nobody to read, and the write then fails where it would end this one.
            _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? pipe.fileHandleForWriting.write(contentsOf: data)
            try? pipe.fileHandleForWriting.close()
        }
        let said = out.fileHandleForReading.readDataToEndOfFile()
        waitUntilExit()
        late.cancel()
        return said
    }
}
