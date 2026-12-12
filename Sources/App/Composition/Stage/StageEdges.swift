#if DEBUG
import Foundation
import QotaFolioCore
import QotaFolioKit

extension AppEdges {
    /// The stage's edges for a lane: the recording named by `QOTAFOLIO_RECORDING`, its player as the
    /// network, its sign-ins in memory as the Keychain, the app's clock at its moment and its zone,
    /// and stand-ins that say what they were asked for the rest. A lane with no recording, or one the
    /// stage refuses, says why on stderr and does not start.
    static func stage(lane: String, identity: AppIdentity, environment: [String: String]) async -> AppEdges {
        let folder = recording(lane: lane, identity: identity, environment: environment)
        let stage: Stage
        do {
            stage = try await Stage.open(
                recording: URL(fileURLWithPath: folder, isDirectory: true),
                store: identity.historyStore(home: .homeDirectory),
                macNow: Date(),
                say: say
            )
        } catch {
            refuse("The stage does not start: \(error)")
        }
        stage.clock.enterZone()
        if stage.seeded {
            HiddenAccounts.store(stage.hidden, in: .standard)
        }
        let photography = Photographer.Options(environment: environment)
        var edges = AppEdges(
            clock: stage.clock.clock,
            network: stage.player,
            itemStore: stage.itemStore,
            browser: PrintingBrowser(say: say),
            alertCenter: PrintingAlertCenter(say: say),
            screenProbe: StageScreenProbe(),
            launchAtLogin: StageLoginItem(),
            updates: updates(environment: environment),
            legacyFiles: stage.recording.legacyFiles,
            claudeHome: claudeHome(identity: identity, environment: environment)
        )
        edges.photography = photography
        return edges
    }

    /// The folder of the recording a lane runs on, `QOTAFOLIO_RECORDING`. A lane with none says why and
    /// exits. The delegate asks before it takes the lease, so a bare start leaves nothing on the Mac.
    static func recording(lane: String, identity: AppIdentity, environment: [String: String]) -> String {
        guard let folder = environment["QOTAFOLIO_RECORDING"], !folder.isEmpty else {
            refuse("\(identity.bundleID) is the lane \(lane), and a lane runs only on a recording. Start it with "
                + "QOTAFOLIO_RECORDING set to a folder of recordings/usage/, as `qfv launch <recording>` does.")
        }
        return folder
    }

    /// The lane's updater: the stage's stand-in, which says a check and asks no server, or the release's own `Updater`
    /// when the launch sets `QOTAFOLIO_UPDATER=sparkle`, as `qfv update` does to watch a new version install itself.
    /// Sparkle's relaunch drops the environment, so that proof writes the knob into its copy's `LSEnvironment`.
    ///
    /// The stage reaches no network, and Sparkle reads its feed from the bundle. So the real updater runs only in a
    /// bundle whose feed is on this Mac's loopback, as `qfv update` patches its scratch copy, and a lane whose bundle
    /// names any other feed refuses to start.
    private static func updates(environment: [String: String]) -> AppUpdates {
        guard let asked = environment["QOTAFOLIO_UPDATER"] else { return .standIn(StageUpdater(say: say)) }
        guard asked == "sparkle" else { refuse("QOTAFOLIO_UPDATER is sparkle or unset, not \(asked).") }
        let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
        guard let feed, URL(string: feed)?.host == "127.0.0.1" else {
            refuse("QOTAFOLIO_UPDATER=sparkle runs the real updater, and a lane reaches no network: the bundle's feed "
                + "must be on 127.0.0.1, as qfv update writes it into its copy, and it is \(feed ?? "missing").")
        }
        return .sparkle(Updater())
    }

    /// One line on the stage's output, at once.
    private static let say: @Sendable (String) -> Void = { line in
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }

    private static func refuse(_ reason: String) -> Never {
        FileHandle.standardError.write(Data("QotaFolio: \(reason)\n".utf8))
        exit(EX_USAGE)
    }
}
#endif
