import Foundation

/// The app's entry under Privacy & Security, Accessibility: macOS keeps it against the app's identifier and its
/// signature, and an app that is gone leaves it behind. Uninstall removes it the way a person does from a terminal,
/// `tccutil reset Accessibility <identifier>`, run from the app's own process for its own identifier and no other.
/// The next copy of the app that asks for the permission then asks afresh.
nonisolated enum AccessEntry {
    /// Removes the entry of `identifier`: whether `tccutil` said it went, and the line it printed.
    static func reset(identifier: String) -> (went: Bool, said: String) {
        let tccutil = Process()
        let said = Pipe()
        tccutil.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        tccutil.arguments = ["reset", "Accessibility", identifier]
        tccutil.standardOutput = said
        tccutil.standardError = said
        do {
            try tccutil.run()
        } catch {
            return (false, "tccutil did not start: \(error.localizedDescription)")
        }
        let text = String(decoding: said.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        tccutil.waitUntilExit()
        let went = tccutil.terminationReason == .exit && tccutil.terminationStatus == 0
        return (went, text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
