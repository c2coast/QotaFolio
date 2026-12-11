#if DEBUG
import Foundation
import QotaFolioCore
import QotaFolioKit

/// A lane's errand: one piece of the app's own work, done by the lane's app before anything starts, and then the
/// process exits. Nothing shows: no window, no item in the menu bar, no lease. `tools/standin --app` and `qfv` prove
/// Connect and Uninstall's core this way, by the lane's identity and from the app's own process. Only a lane runs an
/// errand. Any other identity ignores the knob, and a release build holds none of this.
///
/// - `QOTAFOLIO_ERRAND=connect`: the press of Connect, in the scratch home `QOTAFOLIO_CLAUDE_HOME`. It prints
///   `QF_ERRAND connect <what it did> <the state after>`, and exits 0 when Claude Code is connected.
/// - `QOTAFOLIO_ERRAND=uninstall`: Uninstall's table, `UninstallPlaces`, as Remove My Data runs it: the lane's own
///   places in the home folder, Claude Code's in `QOTAFOLIO_CLAUDE_HOME` when it is set, and this bundle to the
///   Trash, where `QF_TRASHED <path>` says it went. It prints `QF_GONE <place>` or `QF_LEFT <place>` for each place,
///   and exits 0 when none is left. It skips the Accessibility entry, `QF_SKIPPED accessibility`, unless
///   `QOTAFOLIO_ERRAND_ACCESS=1`: that run reaches the person's privacy settings and needs his word, and it prints
///   `QF_ACCESS <0 or 1> <what tccutil said>`.
@MainActor
enum Errand {
    /// The errand's exit code, or none when the launch names no errand.
    static func run(identity: AppIdentity, environment: [String: String]) -> Int32? {
        guard let errand = environment["QOTAFOLIO_ERRAND"], Lane.name(of: identity.bundleID) != nil else { return nil }
        let claudeHome = AppEdges.claudeHome(identity: identity, environment: environment)
        switch errand {
        case "connect":
            guard let claudeHome else { return refuse("connect needs QOTAFOLIO_CLAUDE_HOME, a scratch home's absolute path.") }
            let connection = ClaudeCodeConnection(app: Bundle.main.bundleURL, home: claudeHome)
            let done = connection.connect()
            say("QF_ERRAND connect \(done) \(connection.state)")
            return connection.state == .connected ? 0 : 1
        case "uninstall":
            return uninstall(identity: identity, claudeHome: claudeHome, access: environment["QOTAFOLIO_ERRAND_ACCESS"] == "1")
        default:
            return refuse("QOTAFOLIO_ERRAND is connect or uninstall, not \(errand).")
        }
    }

    private static func uninstall(identity: AppIdentity, claudeHome: URL?, access: Bool) -> Int32 {
        let places = UninstallPlaces.all(on: UninstallPlaces.Mac(
            identity: identity, home: .homeDirectory, claudeHome: claudeHome, app: Bundle.main.bundleURL,
            removeDomain: { UserDefaults.standard.removePersistentDomain(forName: $0) },
            resetAccess: { identifier in
                let (went, said) = AccessEntry.reset(identifier: identifier)
                say("QF_ACCESS \(went ? 1 : 0) \(said)")
                return went
            },
            trash: { bundle in
                var trashed: NSURL?
                guard (try? FileManager().trashItem(at: bundle, resultingItemURL: &trashed)) != nil else { return false }
                say("QF_TRASHED \(trashed?.path ?? "")")
                return true
            }
        ))
        var left = 0
        for place in places {
            if place.kind == .accessibility && !access {
                say("QF_SKIPPED accessibility")
                continue
            }
            let went = place.remove()
            left += went ? 0 : 1
            say("\(went ? "QF_GONE" : "QF_LEFT") \(place.kind.rawValue)" + place.paths.map { " \($0.path)" }.joined())
        }
        return left == 0 ? 0 : 1
    }

    private nonisolated static func say(_ line: String) {
        print(line)
        fflush(stdout)
    }

    private static func refuse(_ why: String) -> Int32 {
        FileHandle.standardError.write(Data("QotaFolio's errand: \(why)\n".utf8))
        return 64
    }
}
#endif
