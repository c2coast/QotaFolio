import AppKit
import Health
import Kit
import OSLog
import QotaFolioKit
import SwiftUI

// The app launched on a recording of `recordings/usage/`, as `ProductionAppRuntime` launches it on the stage, without
// the parts that show on screen: no status item, no panel ordered in, no Settings window, no hub.

/// The app as a launch on the stage leaves it, once its accounts are asked: the store seeded from the recording, the
/// catalog, the sweep, and the Collector, which asks each account once through the recording's player.
@MainActor final class Launched {
    /// A clock for one picture, half a minute past the recording's moment now, so the picture says the same minute however
    /// long the run before it took.
    func freshClock() -> AppClock { AppClock(saying: moment.addingTimeInterval(30), at: Date()) }
    private let moment: Date
    let catalog: AccountCatalog
    let store: AccountsStore
    let visibility: HeldVisibility
    let health: HealthBoard
    /// The login item, on, which the Health list and Settings' switch both read, as the app's one does.
    private let login: StageLoginItem
    /// The preferences of this run, in its scratch folder.
    let defaults: UserDefaults
    let cardDensity: CardDensityChoice

    init(recording: URL, scratch: URL) async throws {
        let file = scratch.appending(path: "history.sqlite")
        let stage = try await Stage.open(recording: recording, store: file, macNow: Date(), say: { _ in })
        stage.clock.enterZone()
        // The launch's clock stands still at the recording's moment, because an opened card's graph is laid out from the
        // time of its account's newest reading. On a clock that ran, that time was as late as the launch was slow, by a
        // quarter of a second to more than one, and the edges of the graph's lines came out a step or two in 255 off.
        let now: @Sendable () -> Date = { [moment = stage.recording.moment] in moment }
        let network = ProviderEndpointGuard(underlying: stage.player, log: Unheard())
        let record = await UsageRecord.opened(store: file, legacy: .recorded(stage.recording.legacyFiles), now: now,
                                              log: Logger(subsystem: AppIdentity.current.bundleID, category: "history"))
        let catalog = AccountCatalog(recorder: record?.recorder)
        let vault = QotaFolioTokenVault(itemStore: stage.itemStore, transport: network, now: now, sink: catalog, log: nil, revokers: [:])
        await catalog.load()
        let reauthenticated = await LaunchSweep.run(catalog: catalog, vault: vault)
        let store = AccountsStore.onTheMac(clock: HeldPollClock(wall: now()), vault: vault, transport: network,
                                           appVersion: "1.0", subsystem: AppIdentity.current.bundleID, history: record?.history)
        for id in reauthenticated.keys { Reconnect.settle(id, signedIn: nil, catalog: catalog, store: store) }
        store.reconcile(accounts: catalog.accounts, reauthenticated: reauthenticated)
        store.setPanelVisible(true)
        store.start()
        // While the Mac is locked the Collector asks only an account that a session reports work on.
        store.reportWork(on: Set(catalog.accounts.map(\.id)))
        // An account that is signed out, or whose answer the recording holds back, never has its asking kept, and its card says so.
        // Every other one has, at the moment itself, where the launch's clock stands.
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline, !catalog.accounts.allSatisfy({ store.askings[$0.id]?.at == stage.recording.moment }) {
            try await Task.sleep(for: .milliseconds(50))
        }
        for account in catalog.accounts where store.askings[account.id]?.at != stage.recording.moment {
            print("\(account.name) has no answer: its card says what the store held")
        }
        // Each account is asked once. Asked again in a long run, three minutes on, its pictures would say the later time.
        store.stop()
        // The panel counts a device code's seconds down only while it is visible.
        store.setPanelVisible(false)
        let login = StageLoginItem()
        login.status = .enabled
        // The recording's accounts on a Mac that is set up, whose person has closed the panel's first steps.
        let host = HealthHost(version: "1.0", accounts: { catalog.accounts }, newestReadings: { store.readings.values.compactMap(\.last?.reading) },
                              refusal: { catalog.reason(of: $0) }, deckIsOn: { true }, claudeCode: { (.connected, nil) }, updating: { .automatic },
                              login: { login.status == .enabled ? .on : .off }, panesAreAllowed: { true }, paneNames: ["Accessibility"])
        defaults = UserDefaults(suiteName: scratch.appending(path: "defaults").path)!
        cardDensity = CardDensityChoice(defaults: defaults)
        health = HealthBoard(defaults: defaults, actions: nothing, read: { host.lines(weeks: []) })
        health.closeFirstSteps()
        await health.refresh()
        (moment, self.catalog, self.store, self.login) = (stage.recording.moment, catalog, store, login)
        visibility = HeldVisibility(hidden: stage.hidden)
    }

    /// The panel's whole content, as `MenuBarPanelController` hosts it, with one of its cards open or none, or with a
    /// question about an account in the cards' place.
    func panel(_ addFlow: any AddFlowPresenting, opened: AccountID? = nil, asking question: AccountPrompt? = nil) -> some View {
        let prompt = AccountPromptState()
        if let question { prompt.ask(question) }
        return PanelRoot(catalog: catalog, store: store, addFlow: addFlow, accountPrompt: prompt, cardDensity: cardDensity,
                         openSettings: {}) { [visibility, health, clock = freshClock()] catalog, store, addFlow in
            PanelContentView(catalog: catalog, store: store, addFlow: addFlow, visibility: visibility, health: health, opened: opened)
                .environment(\.appClock, clock)
        }
    }

    /// The batteries, as the menu bar's item draws them.
    func strip(dark: Bool) -> NSImage {
        let item = HeldItem(dark ? .darkAqua : .aqua)
        let controller = StatusItemController(catalog: catalog, store: store, visibility: visibility,
                                              scheduler: AppCandidacyScheduler(clock: freshClock()), surface: item)
        defer { controller.remove() }
        return StatusStripRenderer().image(for: controller.strip?.batteries ?? [], appearance: item.currentAppearance,
                                           increaseContrast: false, differentiateWithoutColor: false)
    }

    /// Settings' whole content, as `SettingsWindowPresenter` hosts it, opened on one tab.
    func settings(_ tab: SettingsTab) -> some View {
        let alerts = AlertPreferences(defaults: defaults), clock = freshClock()
        return SettingsView(
            updater: HeldUpdater(.ready, automatic: true), launchAtLogin: login, catalog: catalog, addFlow: NoAccounts(),
            visibility: visibility, uninstall: HeldUninstall(.idle), alertPreferences: alerts,
            alerts: AlertDeliverer(store: store, catalog: catalog, preferences: alerts, center: PrintingAlertCenter(say: { _ in }),
                                   clock: clock, defaults: defaults),
            panelShortcut: GlobalShortcutStore(defaults: defaults, center: HotKeyCenter()),
            appearance: AppearancePreferences(defaults: defaults), stripShows: StripPreferences(defaults: defaults),
            deck: DeckSwitch(defaults: defaults, stamp: { _ in nil }), health: health, initialTab: tab
        )
        .environment(\.appClock, clock)
    }

    /// The nth card of the panel, counted from one, or none when it has fewer.
    func card(_ n: Int) -> AccountID? {
        let shown = projectedVisibleAccounts(catalog.accounts, using: visibility)
        return shown.indices.contains(n - 1) ? shown[n - 1].id : nil
    }

    func close() async { await store.closeHistory() }
}

/// The Collector's clock: its waits run as in the app, and the time it writes on a reading stands still.
struct HeldPollClock: PollClock {
    let wall: Date
    private let running = ContinuousPollClock(wall: .mac)

    func now() -> PollInstant { running.now() }
    func wallNow() -> Date { wall }
    func sleep(until deadline: PollInstant, tolerance: Duration?) async throws {
        try await running.sleep(until: deadline, tolerance: tolerance)
    }
}

/// The recording's hidden accounts, held.
@MainActor @Observable final class HeldVisibility: AccountVisibilityControlling {
    let hidden: Set<AccountID>
    init(hidden: Set<AccountID>) { self.hidden = hidden }
    func isVisible(_ accountID: AccountID) -> Bool { !hidden.contains(accountID) }
    func setVisible(_ visible: Bool, for accountID: AccountID) {}
    func visibilityBinding(for accountID: AccountID) -> Binding<Bool> { .constant(isVisible(accountID)) }
}

/// The menu bar's item with no item: the strip's controller draws into it, and nothing reaches the menu bar.
@MainActor final class HeldItem: StatusItemSurface {
    let currentAppearance: MenuBarAppearance
    let placement = MenuBarPlacement.placed
    let placementDescription = "none"
    var onPlacementChange: (() -> Void)?
    var panel: (any PanelToggling)?
    init(_ appearance: MenuBarAppearance) { currentAppearance = appearance }
    func apply(_ strip: Strip, appearance: MenuBarAppearance) {}
    func showPanel() {}
    func togglePanel() {}
    func remove() {}
    func clearSavedStateAndRemove() {}
}

struct Unheard: RedactingLog {
    func emit(_ event: DiagEvent) {}
}
