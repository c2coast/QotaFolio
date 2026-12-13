import AppKit
import Foundation
import OSLog
import SwiftUI
import QotaFolioCore
import QotaFolioKit

@MainActor
final class ProductionAppRuntime {
    private let log: ProductionRedactingLogger
    private let network: any CancellableHTTPTransport
    private let endpointGuard: ProviderEndpointGuard

    /// `AppContainer` reads this and `store` to join each session's post to the Collector, through `SessionWork`.
    let catalog: AccountCatalog
    private let vault: QotaFolioTokenVault

    let store: AccountsStore
    /// The store's record, which keeps what each post of the Room spent. None when the store did not open: then nothing
    /// is kept, and the Room runs as before.
    let record: UsageRecord?
    private let accountLifecycle: AccountLifecycleCoordinator

    private let visibility: PersistedAccountVisibilityController
    private let scheduler: AppCandidacyScheduler

    /// Sparkle, as the app runs it: whether this copy updates itself, `updating()`, and the switch, `isAutomatic`.
    /// Only the release identity has one. A development build and a lane have none, and their Updates tab is shown by
    /// a stand-in that asks no server.
    let updater: Updater?
    /// The Health list reads it, for the line about opening at login.
    let launchAtLogin: any LoginAtStartupControlling

    private let privacy: ScreenPrivacy
    private let alertPreferences: AlertPreferences
    private let alerts: AlertDeliverer
    private let settingsRoute: ProductionSettingsRoute
    private let statusMenu: ProductionStatusMenuController
    private let statusSurface: AppKitStatusItemSurface
    private let statusItem: StatusItemController
    private let panelController: any PanelToggling
    private let uninstall: Uninstall
    private let settingsPresenter: SettingsWindowPresenter
    /// The one place that says whether a Deck may be on screen.
    let deckSwitch: DeckSwitch
    /// The Health list as the panel's first steps and Settings read it. `AppContainer` attaches its reading.
    let health: HealthBoard
    /// Connect Claude Code: its state and the press, for Settings, the first steps and the Health list. None for a
    /// build that connects no Claude Code: a development build or a lane whose launch named no scratch home.
    let claudeCode: ClaudeCodeConnection?

    private var started = false
    #if DEBUG
    private var photographer: Photographer?
    #endif

    /// The app on the Mac's own edges.
    static func make() async throws -> ProductionAppRuntime {
        let log = ProductionRedactingLogger()
        return try await make(on: .mac(identity: .current), log: log)
    }

    /// The app on the edges it is handed. Everything above them is the same code, whichever they are.
    static func make(on edges: AppEdges, log: ProductionRedactingLogger) async throws -> ProductionAppRuntime {
        // Every provider request goes through here. Nothing addressed anywhere but the endpoints
        // named in `ProviderTransportEndpoint` reaches the network, and the guard says so out
        // loud when it refuses one.
        let endpointGuard = ProviderEndpointGuard(underlying: edges.network, log: log)
        // The app's one clock: every time the app writes, says or decides by.
        let clock = edges.clock
        let now: @Sendable () -> Date = { clock.now() }
        let monotonic = SystemMonotonicClock()
        let browser = edges.browser
        let version = appVersion()
        let signIns = ProviderEnvironment(
            transport: endpointGuard,
            appVersion: version,
            now: now,
            clock: monotonic,
            random: SystemRandomBytes(),
            browser: browser,
            log: log
        )

        // The store opens, and the migration from 1.0.0 runs when none has finished, before anything
        // reads it. The accounts are read from it next, and only then does the sweep below look at the
        // Keychain.
        let identity = AppIdentity.current
        let record = await UsageRecord.opened(store: identity.historyStore(home: .homeDirectory), legacy: edges.legacyFiles,
                                              now: now, log: Logger(subsystem: identity.bundleID, category: "history"))
        let catalog = AccountCatalog(recorder: record?.recorder, log: log)
        let vault = QotaFolioTokenVault(
            // The sign-ins' home.
            itemStore: edges.itemStore,
            transport: endpointGuard,
            now: now,
            sink: catalog,
            log: log,
            // Disconnect ends the grant at the provider as well as here, where the provider's folder names a
            // revoke address. The vault holds the refresh token, so the vault is what revokes.
            revokers: Dictionary(uniqueKeysWithValues: AccountProvider.allCases.compactMap { provider in
                ProviderSignIns.revoke(for: provider, in: signIns).map { (provider, $0) }
            })
        )

        await catalog.load()
        let startupReauthenticated = await LaunchSweep.run(catalog: catalog, vault: vault)

        // Each provider's usage request leaves through the same guard as every other request.
        let store = AccountsStore.onTheMac(
            clock: ContinuousPollClock(wall: clock),
            vault: vault,
            transport: endpointGuard,
            appVersion: version,
            subsystem: identity.bundleID,
            history: record?.history
        )
        // A sign-in the sweep found landed and not recorded has no identity of its own yet, so the
        // reconnect rule keeps the account's history and puts its identity in doubt. The launch asks
        // the provider again once it starts.
        for id in startupReauthenticated.keys {
            Reconnect.settle(id, signedIn: nil, catalog: catalog, store: store)
        }
        store.reconcile(
            accounts: catalog.accounts,
            reauthenticated: startupReauthenticated
        )

        let accountLifecycle = AccountLifecycleCoordinator(
            catalog: catalog,
            store: store,
            vault: vault,
            makeSignInFlow: { ProviderSignIns.flow(for: $0, in: signIns) },
            browser: browser,
            monotonic: monotonic,
            log: log,
            makeIdentitySource: { ProviderSignIns.identity(for: $0, in: signIns) }
        )

        let visibility = PersistedAccountVisibilityController(catalog: catalog)
        let scheduler = AppCandidacyScheduler(clock: clock)

        // The panel's global shortcut: ⌃⌥Q until the person records another. What it fires is
        // installed with the status item below.
        let panelShortcut = GlobalShortcutStore()

        // What Settings and the menu show, and the updater behind it, which only the release identity has.
        let updates = edges.updates.shown
        let updater = edges.updates.updater
        let launchAtLogin = edges.launchAtLogin

        // The privacy blanket and the alerts. Both keep their preferences in the app's own
        // defaults domain, beside the account visibility.
        let privacy = ScreenPrivacy(probe: edges.screenProbe)
        let alertPreferences = AlertPreferences()
        // Which appearance QotaFolio's own windows wear. Not the application's: the menu-bar
        // batteries follow the bar they sit in, and `AppearancePreferences` says why.
        let appearancePreferences = AppearancePreferences()
        // Which quantity the menu-bar batteries are drawn to: what this session lets you spend,
        // or what the week still holds.
        let stripPreferences = StripPreferences()
        // A lane's app runs a hub too, so a lane shows no Deck unless its launch asks.
        #if DEBUG
        let deckSwitch = DeckSwitch(defaults: .standard, allowedHere: edges.photography?.showsDeck ?? true)
        #else
        let deckSwitch = DeckSwitch(defaults: .standard)
        #endif
        // At each launch a link of QotaFolio's is pointed at this app again, so a moved app stays connected.
        let claudeCode = edges.claudeHome.map { ClaudeCodeConnection(app: Bundle.main.bundleURL, home: $0) }
        if let kept = claudeCode?.keep() {
            Logger(subsystem: identity.bundleID, category: "link").notice("~/.claude/skills/qotafolio: \(String(describing: kept), privacy: .public)")
        }
        #if DEBUG
        // The photographer's choices are set as the person's own, so the Settings pickers show them.
        if let photography = edges.photography {
            stripPreferences.shows = photography.stripShows ?? stripPreferences.shows
            if let appearance = photography.appearance {
                appearancePreferences.appearance = appearance == .darkAqua ? .dark : .light
            }
        }
        #endif
        let alerts = AlertDeliverer(
            store: store,
            catalog: catalog,
            preferences: alertPreferences,
            center: edges.alertCenter,
            clock: clock
        )

        let settingsRoute = ProductionSettingsRoute()
        let health = HealthBoard(defaults: .standard, actions: .app(
            addFlow: accountLifecycle, catalog: catalog, deck: deckSwitch, launchAtLogin: launchAtLogin, browser: browser,
            updateAutomatically: { updater?.isAutomatic = true }
        ))
        let statusMenu = ProductionStatusMenuController(
            updater: updates,
            store: store,
            privacy: privacy,
            openSettings: settingsRoute.openSettings
        )
        let statusSurface = AppKitStatusItemSurface(rightClickMenu: statusMenu.menu)
        let statusItem = StatusItemController(
            catalog: catalog,
            store: store,
            visibility: visibility,
            scheduler: scheduler,
            surface: statusSurface,
            privacy: privacy,
            stripShows: stripPreferences
        )
        let panelController = MenuBarPanelController(
            catalog: catalog,
            store: store,
            addFlow: accountLifecycle,
            onPanelShown: { [weak statusItem] in
                statusItem?.panelDidBecomeVisible()
            },
            openSettings: settingsRoute.openSettings,
            content: { [weak statusItem] catalog, store, addFlow in
                PanelContentView(
                    catalog: catalog,
                    store: store,
                    addFlow: addFlow,
                    visibility: visibility,
                    privacy: privacy,
                    health: health,
                    menuBarPlacement: { statusItem?.menuBarPlacement ?? .placed }
                )
                .environment(\.appClock, clock)
                .opening(through: browser)
            }
        )
        statusItem.panel = panelController

        // The keyboard's own click on the batteries, from any app.
        panelShortcut.activate { [weak statusItem] in
            statusItem?.togglePanel()
        }

        panelController.dismissalMonitor.escapeHandler = { [weak accountLifecycle] in
            guard let accountLifecycle else { return false }
            switch accountLifecycle.activeFlow {
            case .some(.failed):
                accountLifecycle.acknowledgeFailure()
                return true
            case .some:
                accountLifecycle.cancelActiveFlow(.escape)
                return true
            case nil:
                return false
            }
        }

        let uninstall = Uninstall(
            // The vault, not the Keychain store under it. "Uninstall QotaFolio…" ends the grants it
            // deletes, and the refresh token that ends one never leaves the vault -- so the vault
            // is what does it, with the same `revokers` dictionary Disconnect already uses.
            credentials: vault,
            surroundings: UninstallSurroundings(
                // The store closes with the polling, after the accounts' last write, so its files can go
                // with the support folder.
                stopPolling: {
                    store.stop()
                    await catalog.drainPendingCommits()
                    await store.closeHistory()
                },
                removeStatusItem: { statusItem.clearSavedStateAndRemove() },
                quit: { requestApplicationTermination() }
            ),
            claudeHome: edges.claudeHome
        )

        let settingsPresenter = SettingsWindowPresenter(
            updater: updates,
            launchAtLogin: launchAtLogin,
            catalog: catalog,
            addFlow: accountLifecycle,
            visibility: visibility,
            uninstall: uninstall,
            alertPreferences: alertPreferences,
            alerts: alerts,
            privacy: privacy,
            panelShortcut: panelShortcut,
            appearance: appearancePreferences,
            stripShows: stripPreferences,
            deck: deckSwitch,
            health: health,
            clock: clock,
            browser: browser
        )
        panelController.appearanceSource = { [weak appearancePreferences] in
            appearancePreferences?.nsAppearance
        }
        settingsPresenter.panel = panelController
        settingsRoute.install(settingsPresenter)

        let runtime = ProductionAppRuntime(
            log: log,
            network: edges.network,
            endpointGuard: endpointGuard,
            catalog: catalog,
            vault: vault,
            store: store,
            record: record?.history,
            accountLifecycle: accountLifecycle,
            visibility: visibility,
            scheduler: scheduler,
            updater: updater,
            launchAtLogin: launchAtLogin,
            privacy: privacy,
            alertPreferences: alertPreferences,
            alerts: alerts,
            settingsRoute: settingsRoute,
            statusMenu: statusMenu,
            statusSurface: statusSurface,
            statusItem: statusItem,
            panelController: panelController,
            uninstall: uninstall,
            settingsPresenter: settingsPresenter,
            deckSwitch: deckSwitch,
            health: health,
            claudeCode: claudeCode
        )
        #if DEBUG
        if let photography = edges.photography {
            panelController.takesKeyboardFocus = false
            runtime.photographer = Photographer(
                options: photography, statusSurface: statusSurface, statusItem: statusItem,
                settingsPresenter: settingsPresenter, privacy: privacy
            )
        }
        #endif
        return runtime
    }

    private init(
        log: ProductionRedactingLogger,
        network: any CancellableHTTPTransport,
        endpointGuard: ProviderEndpointGuard,
        catalog: AccountCatalog,
        vault: QotaFolioTokenVault,
        store: AccountsStore,
        record: UsageRecord?,
        accountLifecycle: AccountLifecycleCoordinator,
        visibility: PersistedAccountVisibilityController,
        scheduler: AppCandidacyScheduler,
        updater: Updater?,
        launchAtLogin: any LoginAtStartupControlling,
        privacy: ScreenPrivacy,
        alertPreferences: AlertPreferences,
        alerts: AlertDeliverer,
        settingsRoute: ProductionSettingsRoute,
        statusMenu: ProductionStatusMenuController,
        statusSurface: AppKitStatusItemSurface,
        statusItem: StatusItemController,
        panelController: any PanelToggling,
        uninstall: Uninstall,
        settingsPresenter: SettingsWindowPresenter,
        deckSwitch: DeckSwitch,
        health: HealthBoard,
        claudeCode: ClaudeCodeConnection?
    ) {
        self.log = log
        self.network = network
        self.endpointGuard = endpointGuard
        self.catalog = catalog
        self.vault = vault
        self.store = store
        self.record = record
        self.accountLifecycle = accountLifecycle
        self.visibility = visibility
        self.scheduler = scheduler
        self.updater = updater
        self.launchAtLogin = launchAtLogin
        self.privacy = privacy
        self.alertPreferences = alertPreferences
        self.alerts = alerts
        self.settingsRoute = settingsRoute
        self.statusMenu = statusMenu
        self.statusSurface = statusSurface
        self.statusItem = statusItem
        self.panelController = panelController
        self.uninstall = uninstall
        self.settingsPresenter = settingsPresenter
        self.deckSwitch = deckSwitch
        self.health = health
        self.claudeCode = claudeCode
    }

    /// The one thing a quit waits for.
    ///
    /// `Uninstall` is between deleting the Keychain items and its own finished screen for a few
    /// seconds at most -- every step it runs carries its own deadline, including the single wait
    /// on the grant revokes at the end. Quitting inside that window would leave the removal
    /// half-done with no way back, so the quit is asked to come again -- and it does, because the
    /// removal ends on its own and puts a Quit button in front of the user.
    var ordinaryTerminationIsAllowed: Bool { !uninstall.isRemoving }

    func start() {
        guard !started else { return }
        started = true
        // The person uses QotaFolio while its panel is open, and while a sign-in waits on him in the browser, which is
        // then the active app: an install would quit the app under the sign-in.
        updater?.start(inUse: { [store, accountLifecycle] in store.isPanelVisible || accountLifecycle.activeFlow?.holdsAnUpdate == true })
        store.start()
        accountLifecycle.askIdentitiesInDoubt()
        // The blanket watches for a shared screen from here on; the deliverer watches the
        // readings and asks the system for permission only when an alert is first due.
        privacy.start()
        alerts.start()
        #if DEBUG
        photographer?.start()
        #endif
    }

    /// Puts the panel in front of a user who asked for an app that is already running.
    ///
    /// This runtime's surface is the panel, and the panel hangs from the status item — so the
    /// reveal goes through the status item rather than the panel controller, which would need
    /// an anchor button this runtime does not hold. `showPanel()` answers nothing once the
    /// status item has been removed, which is the right answer after a quit or an uninstall:
    /// a panel with nothing to hang from is not a surface anyone asked for.
    func revealPrimarySurface() {
        guard started else { return }
        statusItem.showPanel()
    }

    /// How long the whole quit waits for the writers that are still running.
    ///
    /// A quit waits for three drains that three different parts of the app own, and each of them
    /// can be changed by someone who is not looking at this function. The budget lives here
    /// because the quit is what spends it: `applicationShouldTerminate` has already answered
    /// `.terminateLater`, and AppKit spins a nested run loop until the reply arrives — so one
    /// unbounded await anywhere below leaves the user with an app that cannot be closed except
    /// through Force Quit. Five seconds is many times a healthy drain of any of the three.
    private static let terminationBudget: Duration = .seconds(5)

    /// The quit, in the order the three authorities need — and the one thing it will not do.
    ///
    /// Account changes close first and their writers get their wait, because a removal whose
    /// credential delete is still in flight is a credential still on the Mac after the user asked
    /// for it to go. Polling stops next, then the accounts' writes are flushed and the store closes,
    /// then the surfaces come down.
    ///
    /// **Nothing here can refuse the quit.** A drain that does not finish inside the budget costs
    /// at worst a rotated refresh token that reached the provider and not the Keychain, or an
    /// authorization state that reverts to the last one written; the next launch gets a 401 or
    /// repairs the row, and asks the user to reconnect if it has to. An app that will not quit is
    /// worse than either.
    func beginOrdinaryTermination() async {
        guard started else { return }
        started = false
        privacy.stop()
        #if DEBUG
        photographer?.stop()
        #endif

        let writers = Task { @MainActor [self] in
            await accountLifecycle.beginOrdinaryShutdown()
            panelController.hide(reason: .termination)
            store.stop()
            // The accounts' last write, then the store closes: after the stop, so nothing is still
            // arriving, and inside the same budget as every other drain. A quit that waits on a disk
            // is still a quit that waits.
            await catalog.drainPendingCommits()
            await store.closeHistory()
        }
        if await awaitWithinTerminationDeadline(
            Self.terminationBudget,
            { await writers.value }
        ) == nil {
            log.emit(
                DiagEvent(
                    provider: nil,
                    operation: .quiesce,
                    outcome: .transient,
                    machineErrorCode: "termination.drain.unfinished"
                )
            )
        }

        visibility.cancelObservation()
        updater?.stop()
        statusItem.remove()
    }

    private static func appVersion(bundle: Bundle = .main) -> String {
        (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? "0"
    }
}
