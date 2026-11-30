#if DEBUG
import AppKit
import QotaFolioCore
import QotaFolioKit
import QotaFolioKitFixtures
import UIFixtures

/// The app over fixture accounts: the real status item, the real panel, the real strip, and
/// nothing behind them but a scenario.
///
/// A debug build launched with `QOTAFOLIO_UI_SCENARIO=<name>` builds this instead of the
/// production runtime. It holds no grant, reaches no network and reads no Keychain, so a Mac
/// with no account can show the panel on any scenario `FixtureUIScenarios.named` knows: `face`,
/// `states`, `new-account`, `mixed`, `device-code`, `recovery`, `empty` or `first-run`. The rest
/// of the environment sets what the lab shows and what it writes:
///
/// - The photographer's knobs, `QOTAFOLIO_UI_APPEARANCE`, `_STRIP`, `_OPEN_PANEL`, `_KEYS` and the rest,
///   are `Photographer`'s, which the stage runs too.
/// - `QOTAFOLIO_UI_EXPANDED=<name>` / `QOTAFOLIO_UI_HOVER=<name>` — read by the card list.
/// - `QOTAFOLIO_UI_ACCOUNTS=<n>` — only the scenario's first `n` accounts are visible; the rest
///   are hidden the way a person hides them in Settings.
/// - `QOTAFOLIO_UI_ALERTS=1` — one poll arrives that finds a spent limit back, and the alert goes
///   through the deliverer to a recording centre that prints it as `QF_ALERT` instead of asking
///   macOS.
/// - `QOTAFOLIO_UI_PUBLISH_FILES=1` — the scenario's accounts and its askings are written into
///   this build's store through the Recorder, as the app keeps them, so `qota` has an app to
///   read. The process prints `QF_PUBLISHED` with the store's path, or `QF_PUBLISH_FAILED` with
///   the error.
///
/// The system is never switched: no appearance change, no accessibility setting, no wallpaper.
@MainActor
final class FixtureAppRuntime: AppRuntime {
    private let catalog: FixtureAccountCatalog
    private let store: FixtureAccountsStore
    private let addFlow: FixtureAddFlowPresenter
    private let visibility: FixtureAccountVisibilityController
    private let scheduler: AppCandidacyScheduler
    private let statusSurface: AppKitStatusItemSurface
    private let statusItem: StatusItemController
    private let panelController: MenuBarPanelController<PanelContentView>
    private let privacy: ScreenPrivacy
    private let alerts: AlertDeliverer
    private let alertCenter: FixtureAlertCenter
    private let panelShortcut: GlobalShortcutStore
    private let settingsPresenter: SettingsWindowPresenter
    private let defaults: UserDefaults
    private let defaultsDomain: String
    private let scenario: FixtureUIScenario
    private let options: Options
    private let photographer: Photographer
    private var started = false

    struct Options {
        var photography: Photographer.Options
        var deliversAlerts = false
        /// How many of the scenario's accounts are visible. The rest are hidden the way a person
        /// hides them in Settings.
        var visibleAccounts: Int?
    }

    static func make(environment: [String: String]) -> FixtureAppRuntime? {
        guard let name = environment["QOTAFOLIO_UI_SCENARIO"] else { return nil }
        guard let scenario = FixtureUIScenarios.named(name) else {
            fputs("QotaFolio: no fixture scenario named \(name)\n", stderr)
            return nil
        }
        var options = Options(photography: Photographer.Options(environment: environment))
        options.deliversAlerts = environment["QOTAFOLIO_UI_ALERTS"] == "1"
        options.visibleAccounts = environment["QOTAFOLIO_UI_ACCOUNTS"].flatMap(Int.init)
        return FixtureAppRuntime(scenario: scenario, options: options)
    }

    private init(scenario: FixtureUIScenario, options: Options) {
        let catalog = FixtureAccountCatalog(
            accounts: scenario.accounts,
            loadState: scenario.loadState,
            recoveryAdvisory: scenario.recoveryAdvisory
        )
        let store = FixtureAccountsStore(snapshots: scenario.snapshots, pollStatus: scenario.pollStatus)
        store.replay(polls: scenario.history?.polls ?? scenario.snapshots.mapValues { [$0] }, statuses: scenario.pollStatus)
        let addFlow = FixtureAddFlowPresenter(
            activeFlow: scenario.activeFlow,
            activeFlowProvider: scenario.activeFlowProvider,
            providersByAccount: Dictionary(uniqueKeysWithValues: scenario.accounts.map { ($0.id, $0.provider) })
        )
        // A fleet the size of the one being looked at. Five accounts fill the panel to its
        // ceiling and the list scrolls inside a window that never moves; two or three is the
        // shape most people have, and the shape in which the panel's own height is the motion.
        let hidden = options.visibleAccounts.map { Set(scenario.accounts.dropFirst(max(0, $0)).map(\.id)) } ?? []
        let visibility = FixtureAccountVisibilityController(hiddenAccountIDs: hidden)
        let scheduler = AppCandidacyScheduler(clock: .mac)

        // Preferences of the lab's own, emptied when it starts and when it quits: nothing a
        // photograph sets survives into the next one. One domain per identity is enough, because
        // the lease lets one copy run, so a lab that was killed leaves one domain for the next
        // launch to empty, not a file per launch.
        let defaultsDomain = AppIdentity.current.preferencesDomain + ".fixture"
        guard let defaults = UserDefaults(suiteName: defaultsDomain) else {
            preconditionFailure("UserDefaults refuses only the app's own domain and the global one, and \(defaultsDomain) is neither.")
        }
        defaults.removePersistentDomain(forName: defaultsDomain)
        let photography = options.photography
        let probe: any ScreenWatcherProbing = photography.realProbe
            ? SkyLightScreenWatcherProbe()
            : FixtureScreenWatcherProbe(isAvailable: photography.probeAvailable, watched: photography.screenShared)
        let privacy = ScreenPrivacy(probe: probe, defaults: defaults)
        let alertCenter = FixtureAlertCenter(status: .notDetermined, grantsWhenAsked: true)
        alertCenter.printsDeliveries = true
        let alertPreferences = AlertPreferences(defaults: defaults)
        let appearancePreferences = AppearancePreferences(defaults: defaults)
        let stripPreferences = StripPreferences(defaults: defaults)
        stripPreferences.shows = photography.stripShows ?? .standard
        let alerts = AlertDeliverer(store: store, catalog: catalog, preferences: alertPreferences, center: alertCenter, clock: .mac, defaults: defaults)

        let statusSurface = AppKitStatusItemSurface()
        let statusItem = StatusItemController(
            catalog: catalog,
            store: store,
            visibility: visibility,
            scheduler: scheduler,
            surface: statusSurface,
            privacy: privacy,
            stripShows: stripPreferences
        )
        let placementHidden = photography.placementHidden
        let settingsRoute = FixtureSettingsRoute()
        let panelController = MenuBarPanelController(
            catalog: catalog,
            store: store,
            addFlow: addFlow,
            onPanelShown: { [weak statusItem] in statusItem?.panelDidBecomeVisible() },
            openSettings: { settingsRoute.presenter?.present() },
            content: { _, _, _ in
                PanelContentView(
                    catalog: catalog,
                    store: store,
                    addFlow: addFlow,
                    visibility: visibility,
                    privacy: privacy,
                    menuBarPlacement: { placementHidden ? .hiddenByMenuBarSettings : .placed }
                )
            }
        )
        // The fixture's own throwaway defaults, so a photograph's recording is discarded
        // at quit with everything else — and the same ⌃⌥Q as production, so the shortcut
        // can be proven on the real panel over fixture accounts.
        let panelShortcut = GlobalShortcutStore(defaults: defaults)

        let settingsPresenter = SettingsWindowPresenter(
            updater: FixtureSettingsUpdater(),
            launchAtLogin: FixtureLoginAtStartupController(),
            catalog: catalog,
            addFlow: addFlow,
            visibility: visibility,
            uninstall: FixtureUninstallPresenter(),
            alertPreferences: alertPreferences,
            alerts: alerts,
            privacy: privacy,
            panelShortcut: panelShortcut,
            appearance: appearancePreferences,
            stripShows: stripPreferences,
            clock: .mac
        )
        settingsPresenter.initialTab = .general
        settingsPresenter.panel = panelController
        settingsRoute.presenter = settingsPresenter
        // The photographer's appearance is set as the person's own choice, in this launch's
        // throwaway defaults: one path, and the whole app then wears the form that was asked for
        // — the panel, the Settings window, and the picker showing which one it is.
        if let appearance = photography.appearance {
            appearancePreferences.appearance = appearance == .darkAqua ? .dark : .light
        }
        panelController.appearanceSource = { [weak appearancePreferences] in
            appearancePreferences?.nsAppearance
        }
        // Only a keyboard walk needs the panel to have the keyboard. A photograph does not, and a
        // key panel would swallow whatever someone at this Mac types while it is up.
        panelController.takesKeyboardFocus = photography.takesKeyboardFocus
        statusItem.panel = panelController
        let photographer = Photographer(options: photography, statusSurface: statusSurface, statusItem: statusItem,
                                        settingsPresenter: settingsPresenter, privacy: privacy,
                                        glassFrame: { [weak panelController] in panelController?.glassFrame })

        self.scenario = scenario
        self.options = options
        self.catalog = catalog
        self.store = store
        self.addFlow = addFlow
        self.visibility = visibility
        self.scheduler = scheduler
        self.statusSurface = statusSurface
        self.statusItem = statusItem
        self.panelController = panelController
        self.privacy = privacy
        self.alerts = alerts
        self.alertCenter = alertCenter
        self.panelShortcut = panelShortcut
        self.settingsPresenter = settingsPresenter
        self.defaults = defaults
        self.defaultsDomain = defaultsDomain
        self.photographer = photographer
    }

    var ordinaryTerminationIsAllowed: Bool { true }

    func start() {
        guard !started else { return }
        started = true
        panelShortcut.activate { [weak self] in
            self?.statusItem.togglePanel()
        }
        // `qota` reads the store, and a fixture build holds none — this writes the scenario into
        // one, as the app does, so `qota status` can be run against it on a Mac with no grant.
        if ProcessInfo.processInfo.environment["QOTAFOLIO_UI_PUBLISH_FILES"] == "1" {
            publishScenarioFiles()
        }
        store.start()
        if options.photography.realProbe {
            privacy.start()
        }
        if options.deliversAlerts {
            alerts.start()
            if let (id, poll) = Self.pollBringingBackASpentLimit(scenario, at: Date()) {
                store.record(poll, for: id)
                let next = UsageSnapshot(provider: poll.provider, readings: poll.readings, planName: poll.planName,
                                         extraUsage: poll.extraUsage, credits: poll.credits, fetchedAt: poll.fetchedAt + 1)
                Task { @MainActor [store] in
                    try? await Task.sleep(for: .seconds(1))
                    store.record(next, for: id)
                }
            }
        }
        photographer.start()
    }

    func revealPrimarySurface() {
        guard started else { return }
        statusItem.showPanel()
    }

    func beginOrdinaryTermination() async {
        guard started else { return }
        started = false
        panelController.hide(reason: .termination)
        photographer.stop()
        store.stop()
        statusItem.remove()
        privacy.stop()
        panelShortcut.deactivate()
        defaults.removePersistentDomain(forName: defaultsDomain)
    }

    /// Writes the scenario's accounts and its askings into this build's store, as the app keeps them, so
    /// `qota` reads them as it reads the app's. `QF_PUBLISHED` prints the store's path once both are
    /// written.
    private func publishScenarioFiles() {
        let scenario = scenario
        Task {
            do {
                let store = AppIdentity.current.historyStore(home: .homeDirectory)
                try await FixtureHistoryStore.write(
                    accounts: scenario.accounts,
                    polls: scenario.history?.polls ?? scenario.snapshots.mapValues { [$0] },
                    statuses: scenario.pollStatus,
                    to: store
                )
                print("QF_PUBLISHED \(store.path)")
            } catch {
                print("QF_PUBLISH_FAILED \(error)")
            }
            fflush(stdout)
        }
    }

    /// A poll of the first account whose newest snapshot has a limit at 100 percent, read a moment
    /// later with that limit at nothing and the same reset.
    private static func pollBringingBackASpentLimit(_ scenario: FixtureUIScenario, at time: Date) -> (AccountID, UsageSnapshot)? {
        for account in scenario.accounts {
            guard let last = scenario.snapshots[account.id],
                  let spent = last.readings.firstIndex(where: { $0.window.usedPercent >= 100 && $0.window.resetsAt != nil })
            else { continue }
            var readings = last.readings
            let reading = readings[spent]
            readings[spent] = UsageReading(
                scope: reading.scope,
                period: reading.period,
                window: UsageWindow(usedPercent: 0, resetsAt: reading.window.resetsAt, severity: nil)
            )
            let poll = UsageSnapshot(
                provider: last.provider,
                readings: readings,
                planName: last.planName,
                extraUsage: last.extraUsage,
                credits: last.credits,
                fetchedAt: max(time, last.fetchedAt + 1)
            )
            return (account.id, poll)
        }
        return nil
    }

}

/// Hands the panel's Open Settings to a presenter built after the panel: the panel needs the
/// route before the presenter exists, and the presenter needs the panel.
@MainActor
private final class FixtureSettingsRoute {
    var presenter: SettingsWindowPresenter?
}
#endif
