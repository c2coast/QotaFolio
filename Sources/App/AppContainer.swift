import AppKit
import Kit
import OSLog
import Panes
import QotaFolioKit

/// The app, built once and held for as long as the process runs.
@MainActor
final class AppContainer {
    private let runtime: ProductionAppRuntime
    /// The Room's socket. The app holds it while it holds the single-instance lease, which the delegate took
    /// before it made this container and lets go only after `beginOrdinaryTermination`.
    private let hub: AppHub
    /// The Decks over iTerm2's windows: the one reader of the hub's decks and of the Deck's switch. None in a lane whose
    /// launch did not ask for the Deck, and when the bundle holds no page.
    private let decks: DeckHolder?
    #if DEBUG
    /// What a lane's Decks show, for `qfv deck`, when its launch names a file.
    private var deckReport: DeckReport?
    #endif

    /// Each post the hub takes reports its session's work: the accounts its week falls on are asked as soon as
    /// their newest reading is 180 seconds old. What a post spent goes into the store's record. A lane joins its hub
    /// the same way, as the stage is the real wiring on a recording: the lane's socket is its own and no link names
    /// it, and its store asks the recording's player, never the network. `/deck` typed in a session is a press of the
    /// Deck's switch, and so is the hide button on a Deck. A lane whose launch did not ask for the Deck hands the hub
    /// no switch, as it keeps no Deck.
    private init(runtime: ProductionAppRuntime, deckReport: URL? = nil) {
        self.runtime = runtime
        let identity = AppIdentity.current
        let health = Self.health(runtime: runtime, identity: identity)
        let hub = AppHub(socket: identity.hubSocket(home: .homeDirectory), subsystem: identity.bundleID,
                         posted: { [catalog = runtime.catalog, store = runtime.store] week in
                             SessionWork.report(week, among: catalog.accounts, to: store)
                         },
                         spent: { [record = runtime.record] in await record?.keep($0) },
                         health: { health.text(weeks: $0) },
                         deck: runtime.deckSwitch.allowedHere ? runtime.deckSwitch.press : nil,
                         estimate: { [record = runtime.record] in await record?.estimate($0, from: $1) ?? .noRecord })
        self.hub = hub
        // The panel's first steps and Settings' Health list read the same lines, with the Room's weeks. A press of
        // Connect makes the link, and the board reads the lines again at once, so the line says what the press did.
        runtime.health.attach(read: { health.lines(weeks: await hub.weeks()) },
                              connectClaudeCode: { [claudeCode = runtime.claudeCode] in claudeCode?.connect() })
        if runtime.deckSwitch.allowedHere {
            decks = DeckPage.folder().map {
                DeckHolder(page: $0, preferences: .standard, subsystem: identity.bundleID,
                           hide: { [deckSwitch = runtime.deckSwitch] in _ = deckSwitch.press(.off, for: $0) })
            }
            if decks == nil {
                Logger(subsystem: identity.bundleID, category: "deck").error("The bundle holds no Deck's page, so no Deck shows.")
            }
        } else {
            decks = nil
        }
        #if DEBUG
        if let decks, let deckReport { self.deckReport = DeckReport(holder: decks, file: deckReport) }
        #endif
    }

    /// The Health list's side of the app: each fact read where the app keeps it. `qota doctor` asks the hub for its text.
    private static func health(runtime: ProductionAppRuntime, identity: AppIdentity) -> HealthHost {
        HealthHost(
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development",
            accounts: { [catalog = runtime.catalog] in catalog.accounts },
            newestReadings: { [store = runtime.store] in store.readings.values.compactMap(\.last?.reading) },
            refusal: { [catalog = runtime.catalog] in catalog.reason(of: $0) },
            deckIsOn: { [deck = runtime.deckSwitch] in deck.isOn },
            // A build that connects nothing has no Claude Code line, as one with no login item has none for it.
            claudeCode: { [claudeCode = runtime.claudeCode] in claudeCode?.reading() },
            // Only the release identity has an updater, and a build with none has no line for updates.
            updating: { [updater = runtime.updater] in updater?.updating() },
            // Only the release identity has a login item.
            login: { [login = runtime.launchAtLogin] in
                guard identity.bundleID == AppIdentity.productionBundleID else { return nil }
                login.refresh()
                return switch login.status {
                case .enabled: .on
                case .disabled: .off
                case .requiresApproval: .waitingForApproval
                }
            },
            panesAreAllowed: { PaneAccess.isAllowed },
            panesMayAsk: PaneAccess.mayAsk
        )
    }

    static func make() async -> AppContainer {
        #if DEBUG
        // A lane runs the stage and nothing else: the real wiring on a recording, which never builds
        // the edges that reach the network and the login Keychain.
        if let lane = Lane.name(of: AppIdentity.current.bundleID) {
            let edges = await AppEdges.stage(lane: lane, identity: .current, environment: ProcessInfo.processInfo.environment)
            carryLegacySettings(identity: .current)
            return AppContainer(runtime: await ProductionAppRuntime.make(on: edges, log: ProductionRedactingLogger()),
                                deckReport: edges.photography?.deckReport)
        }
        #endif
        carryLegacySettings(identity: .current)
        keepCommandLink(identity: .current)
        return AppContainer(runtime: await ProductionAppRuntime.make())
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

    func start() {
        runtime.start()
        hub.start()
        var told = hub.decks
        #if DEBUG
        if let deckReport { told = deckReport.tee(told) }
        #endif
        decks?.start(decks: told, choices: runtime.deckSwitch.changes())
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
