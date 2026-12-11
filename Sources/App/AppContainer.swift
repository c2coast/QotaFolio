import AppKit
import OSLog
import QotaFolioCore
import QotaFolioKit

/// The app, built once and held for as long as the process runs.
@MainActor
final class AppContainer {
    private let runtime: ProductionAppRuntime
    /// The Room's socket. The app holds it while it holds the single-instance lease, which the delegate took
    /// before it made this container and lets go only after `beginOrdinaryTermination`.
    private let hub: AppHub
    /// The Decks over iTerm2's windows: the one reader of the hub's decks and of the Deck's switch. None when the
    /// bundle holds no page.
    private let decks: DeckHolder?
    #if DEBUG
    /// What a lane's Decks show, for `qfv deck`, when its launch names a file.
    private var deckReport: DeckReport?
    #endif

    /// Each post the hub takes reports its session's work: the accounts its week falls on are asked as soon as
    /// their newest reading is 180 seconds old. A lane joins its hub the same way, as the stage is the real
    /// wiring on a recording: the lane's socket is its own and no link names it, and its store asks the
    /// recording's player, never the network.
    private init(runtime: ProductionAppRuntime, deckReport: URL? = nil) {
        self.runtime = runtime
        let identity = AppIdentity.current
        hub = AppHub(socket: identity.hubSocket(home: .homeDirectory), subsystem: identity.bundleID,
                     posted: { [catalog = runtime.catalog, store = runtime.store] week in
                         SessionWork.report(week, among: catalog.accounts, to: store)
                     })
        decks = DeckPage.folder().map { DeckHolder(page: $0, preferences: .standard, subsystem: identity.bundleID) }
        if decks == nil {
            Logger(subsystem: identity.bundleID, category: "deck").error("The bundle holds no Deck's page, so no Deck shows.")
        }
        #if DEBUG
        if let decks, let deckReport { self.deckReport = DeckReport(holder: decks, file: deckReport) }
        #endif
    }

    static func make() async throws -> AppContainer {
        #if DEBUG
        // A lane runs the stage and nothing else: the real wiring on a recording, which never builds
        // the edges that reach the network and the login Keychain.
        if let lane = Lane.name(of: AppIdentity.current.bundleID) {
            let edges = await AppEdges.stage(lane: lane, identity: .current, environment: ProcessInfo.processInfo.environment)
            carryLegacySettings(identity: .current)
            return AppContainer(runtime: try await ProductionAppRuntime.make(on: edges, log: ProductionRedactingLogger()),
                                deckReport: edges.photography?.deckReport)
        }
        #endif
        carryLegacySettings(identity: .current)
        keepCommandLink(identity: .current)
        return AppContainer(runtime: try await ProductionAppRuntime.make())
    }

    /// Keeps the command link for the release identity and logs its outcome.
    private static func keepCommandLink(identity: AppIdentity) {
        let kept = CommandLink.keep(app: Bundle.main.bundleURL, identity: identity, home: .homeDirectory)
        Logger(subsystem: identity.bundleID, category: "link").notice("~/.local/bin/qota: \(String(describing: kept), privacy: .public)")
    }

    /// Carries version 1.0.0's settings into the home domain before anything reads a setting or Sparkle
    /// starts. A carry that cannot read the old file writes nothing, and the next launch tries again.
    private static func carryLegacySettings(identity: AppIdentity) {
        let log = Logger(subsystem: identity.bundleID, category: "settings")
        let file = identity.legacyPreferencesFile(home: .homeDirectory)
        do {
            if let keys = try LegacySettings.carry(from: file, into: .standard, domain: identity.preferencesDomain) {
                log.notice("The settings of 1.0.0 are carried: the home domain holds \(keys, privacy: .public) keys.")
            }
        } catch {
            // The domain and the code say why, and leave the path, with the user's name in it, out of the log.
            let reason = error as NSError
            log.error("The settings of 1.0.0 could not be read, and nothing was carried: \(reason.domain, privacy: .public) \(reason.code, privacy: .public)")
        }
    }

    var ordinaryTerminationIsAllowed: Bool {
        runtime.ordinaryTerminationIsAllowed
    }

    /// The one place that says whether the Deck may be on screen, and tells when that changes.
    var deckSwitch: DeckSwitch {
        runtime.deckSwitch
    }

    func start() {
        runtime.start()
        hub.start()
        var told = hub.decks
        #if DEBUG
        if let deckReport { told = deckReport.tee(told) }
        #endif
        decks?.start(decks: told, isOn: deckSwitch.changes())
    }

    /// Puts the panel in front of a user who just asked for an app that is already running.
    ///
    /// The app has no window of its own to raise, so a second launch and a Finder reopen both
    /// arrive at the delegate with nothing to do. This is what they do instead.
    func revealPrimarySurface() {
        runtime.revealPrimarySurface()
    }

    func beginOrdinaryTermination() async {
        decks?.stop()
        #if DEBUG
        deckReport?.stop()
        #endif
        await hub.stop()
        await runtime.beginOrdinaryTermination()
    }
}
