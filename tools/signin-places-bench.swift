import AppKit
import Kit
import Observation
import OSLog
import Store
@testable import QotaFolioKit
import SwiftUI
import Synchronization

// The bench of tools/signin-places: the app's own coordinator, list, vault and sign-in flows, the panel's controller and
// Settings' presenter with their real views, wired as `ProductionAppRuntime` wires them, on a Mac that only writes down
// what it is told. Its windows are made and laid out, and never ordered onto a screen.

@MainActor final class Bench {
    let record = Record()
    let keyboard = Keyboard()
    let clock = MovedClock()
    let servers: Servers
    let identity = NamedIdentity()
    let keychain = SlowKeychain()
    /// The page each attempt of Anthropic's waits on, the newest last.
    private let pages = Pages()
    var page: ReturnPage { pages.newest }

    let catalog: AccountCatalog
    /// The list's file, or nil when the scenario begins with a list that cannot be read.
    let recorder: Recorder?
    /// Whether a card is one line.
    let density: CardDensityChoice
    let coordinator: AccountLifecycleCoordinator
    let store: ToldStore
    let uninstall = SetUninstall()
    /// The app's own, with the bench's preferences, so that a scenario can hide only what a person can.
    let visibility: PersistedAccountVisibilityController
    /// Where macOS put the batteries, as the status item would say it. Where a scenario makes the item, the item says it.
    let batteriesAre = SetPlacement()
    /// The menu bar's item, which an `item-` scenario makes with `makesItem()`, and nil in every other.
    var item: BenchItem?
    /// The person's choice of week or session for the batteries, on Settings.
    let stripShows: StripPreferences
    /// The person's choice of light or dark, on Settings.
    let appearance: AppearancePreferences
    private(set) var controller: MenuBarPanelController!
    private(set) var presenter: SettingsWindowPresenter!

    // What the Mac holds, as the calls leave it.
    private(set) var panel: MenuBarPanel?
    var panelIsShown = false
    private(set) var settings: NSWindow?
    var settingsAreOpen = false
    /// What the sheet asks for, and the sheet's content while it is drawn.
    private(set) var asksForSheet: Binding<Bool>?
    private(set) var sheet: NSWindow?
    private var drawSheet: () -> AnyView = { AnyView(EmptyView()) }
    private(set) var here: (id: Int, handler: (NSEvent) -> NSEvent?)?
    private(set) var elsewhere: (id: Int, handler: (NSEvent) -> Void)?
    private var watches = 0
    /// Whether an element is written with the whole of its value and with what describes the value, and a menu's item with its
    /// checkmark. The `open-panel-` scenarios ask for it. The others keep the first 160 characters and neither.
    var writesAll = false
    /// The room that the slab has on the screen, where a scenario needs the app's own function to place the window, or nil for a
    /// window that is high enough for anything.
    var room: Double?
    /// The frame that the app's own function sets for the panel's window at this showing, told where the batteries are by the
    /// scenario. It is read from a window with nothing in it, which nothing can make higher.
    private(set) var setFrame: NSRect?
    private var updateWaits = false
    /// The batteries' button, in a window of its own that no screen shows and that is wider than the button, so that a click can
    /// be in the window and beside the button.
    let batteries = NSStatusBarButton(frame: NSRect(x: 0, y: 0, width: 40, height: 22))
    let bar = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 80, height: 22), styleMask: .borderless, backing: .buffered, defer: false)

    /// The app launched on a list of these accounts, each connected but those whose sign-in ended. With `usage`, which is what
    /// the store holds of each account by name, the app's clock says `Afternoon.now`.
    init(accounts: [String] = [], ended: Set<String> = [], hidden: Set<String> = [], usage: [String: Usage] = [:], keyboard: Bool = true,
         readable: Bool = true, in scratch: URL) async throws {
        let folder = scratch.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: folder.appending(path: "defaults").path)!
        let moment = usage.isEmpty ? Date() : Afternoon.now
        servers = Servers(codeExpires: moment.addingTimeInterval(900))
        let opened = await UsageRecord.opened(store: folder.appending(path: "history.sqlite"), legacy: .recorded(folder.appending(path: "none")),
                                              now: { moment }, log: Logger(subsystem: "net.c2coast.QotaFolio.dev.places", category: "store"))
        recorder = readable ? opened?.recorder : nil
        density = CardDensityChoice(defaults: defaults)
        appearance = AppearancePreferences(defaults: defaults)
        stripShows = StripPreferences(defaults: defaults)
        let catalog = AccountCatalog(recorder: recorder)
        await catalog.load()
        var hiddenIDs: Set<AccountID> = []
        for (order, name) in accounts.enumerated() {
            let id = try catalog.reserveAddSlot(name: name, provider: .anthropic)
            try catalog.finalizeAdd(id, revision: CredentialRevision(rawValue: UUID()))
            catalog.recordProviderIdentity(.init(accountKey: "acct-\(order)", organizationKey: nil), inDoubt: false, for: id)
            if ended.contains(name) { catalog.markNeedsReauthentication(id, failedRevision: nil) }
            if hidden.contains(name) { hiddenIDs.insert(id) }
        }
        await catalog.drainPendingCommits()
        self.catalog = catalog
        HiddenAccounts.store(hiddenIDs, in: defaults)
        visibility = PersistedAccountVisibilityController(catalog: catalog, defaults: defaults)
        let store = ToldStore(on: record, catalog)
        self.store = store
        for account in catalog.accounts { if let held = usage[account.name] { store.holds(held, of: account.id) } }
        let browser = HeardBrowser(record: record, keyboard: self.keyboard)
        let vault = QotaFolioTokenVault(itemStore: keychain, transport: servers, now: { moment }, sink: catalog, log: nil, revokers: [:])
        let alertPreferences = AlertPreferences(defaults: defaults), appClock = AppClock(saying: moment, at: Date())
        let alerts = AlertDeliverer(store: store, catalog: catalog, preferences: alertPreferences, center: PrintingAlertCenter(say: { _ in }),
                                    clock: appClock, defaults: defaults)
        coordinator = AccountLifecycleCoordinator(
            catalog: catalog, store: store, vault: vault,
            removed: RemovedAccounts(catalog: catalog, store: opened, files: .recorded(folder), alerts: alerts, log: Unheard()),
            makeSignInFlow: { [servers, clock, pages, bytes = CountedBytes()] provider in
                if provider == .openai {
                    return OpenAIOAuthAcquirer(transport: servers, browser: browser, clock: clock, now: { moment }, log: Unheard())
                }
                return AnthropicOAuthAcquirer(transport: servers, makeListener: { pages.next() }, browser: browser, random: bytes, clock: clock,
                                              now: { moment }, log: Unheard())
            },
            browser: browser, monotonic: clock, log: Unheard(),
            makeIdentitySource: { [identity] _ in identity })
        bar.contentView?.addSubview(batteries)
        AccessibilityAnnouncer.voice = Voice(
            announce: { [record] in record.draws("voice.announce(\($0))", in: record.reading) },
            layoutChanged: { [record] in record.draws("voice.layoutChanged()", in: record.reading) },
            screenChanged: { [record] in record.draws("voice.screenChanged()", in: .sheet) })
        wire(defaults: defaults, clock: appClock, browser: browser, alerts: alerts, alertPreferences: alertPreferences)
        controller.takesKeyboardFocus = keyboard
    }

    /// The panel and Settings, wired as `ProductionAppRuntime.make(on:)` wires them.
    private func wire(defaults: UserDefaults, clock: AppClock, browser: any BrowserOpening, alerts: AlertDeliverer, alertPreferences: AlertPreferences) {
        let health = HealthBoard(defaults: defaults, actions: HealthActions(
            addAccount: {}, signIn: { _ in }, connectClaudeCode: {}, turnDeckOn: {}, allowPanes: {}, updateAutomatically: {}, openAtLogin: {},
            openLoginItemsSettings: {}))
        health.closeFirstSteps()
        controllerFlow = flow(of: "the panel's controller")
        let menuBarPlacement: () -> MenuBarPlacement = { [weak self, batteriesAre] in self?.item?.controller.menuBarPlacement ?? batteriesAre.now }
        controller = MenuBarPanelController(
            catalog: catalog, store: store, addFlow: controllerFlow, cardDensity: density, mac: panelMac(), menuBarPlacement: menuBarPlacement,
            onPanelShown: { [record, weak self] in
                record.call("the panel's controller says onPanelShown(), at which the app draws its batteries again")
                self?.item?.controller.panelDidBecomeVisible()
            },
            openSettings: { [weak self] in self?.presenter.present() },
            quit: { [record] in record.call("the panel calls the app's quit, which in the app quits QotaFolio") },
            content: { [visibility, keyboard, panelFlow = flow(of: "the panel", .panel), weak self] catalog, store, _ in
                AnyView(PanelContentView(catalog: catalog, store: store, addFlow: panelFlow, visibility: visibility, health: health,
                                         menuBarPlacement: menuBarPlacement)
                    .environment(\.appClock, clock)
                    .environment(\.timeZone, Afternoon.zone)
                    .opening(through: browser)
                    .environment(\.countdown, self?.countdown(in: .panel))
                    .modifier(KeyWindow(place: .panel, keyboard: keyboard)))
            })
        settingsFlow = flow(of: "Settings", .settings)
        presenter = SettingsWindowPresenter(
            updater: StageUpdater(say: { _ in }), launchAtLogin: StageLoginItem(), catalog: catalog, addFlow: settingsFlow,
            visibility: visibility, uninstall: uninstall, alertPreferences: alertPreferences, alerts: alerts,
            panelShortcut: GlobalShortcutStore(defaults: defaults, center: HotKeyCenter()), appearance: appearance,
            stripShows: stripShows, deck: DeckSwitch(defaults: defaults, stamp: { _ in nil }), health: health,
            clock: clock, browser: browser, mac: settingsMac(clock: clock, browser: browser))
        controller.appearanceSource = { [weak appearance] in appearance?.nsAppearance }
        presenter.initialTab = .accounts
        presenter.panel = controller
    }

    private(set) var settingsFlow: HeardFlow!
    /// The panel's controller takes Escape and every other way out through one flow. The files name Escape's calls apart.
    private(set) var controllerFlow: HeardFlow!

    /// The coordinator as one part of the app reaches it.
    func flow(of who: String, _ place: Place? = nil) -> HeardFlow {
        HeardFlow(coordinator, of: who, place, on: record) { [catalog] id in catalog.accounts.first { $0.id == id }?.name ?? "an account that is gone" }
    }

    // MARK: - The Mac, which writes down what it is told

    private func panelMac() -> PanelMac {
        PanelMac(
            isShown: { [weak self] _ in self?.panelIsShown ?? false },
            place: { [weak self] panel, button, ceiling, rowShows in
                self?.panel = panel
                if let self, let room = self.room {
                    let empty = MenuBarPanel()
                    HeldScreen.whileRoomIs(room, under: button) {
                        PanelMac.live.place(empty, button, SlabCeiling(), self.batteriesAre.now.showsRowInPanel)
                        PanelMac.live.place(panel, button, ceiling, rowShows)
                    }
                    self.setFrame = empty.frame
                } else {
                    panel.setContentSize(NSSize(width: PanelLayout.windowWidth, height: 900))
                }
                self?.record.call("panel.place(under \(button == nil ? "the middle of the menu bar" : "the batteries"))")
            },
            light: { [record] in if $0 != nil { record.call("batteries.light(\($1))") } },
            focus: { [record] in if $0 != nil { record.call("batteries.focus()") } },
            showWithKeyboard: { [weak self] _ in
                self?.shows("panel.showWithKeyboard()")
                self?.keyboard.place = .panel
            },
            showWithoutKeyboard: { [weak self] _ in self?.shows("panel.showWithoutKeyboard()") },
            putAway: { [weak self] _ in
                self?.record.call("panel.putAway()")
                self?.panelIsGone()
            },
            activate: { [record] in record.call("app.activate(), asked by the panel") },
            watchHere: { [weak self] mask, handler in
                guard let self else { return nil }
                watches += 1
                here = (watches, handler)
                record.call("mac.watchHere(\(mask.contains(.keyDown) ? "clicks and keys" : "clicks"))")
                return watches
            },
            watchElsewhere: { [weak self] mask, handler in
                guard let self else { return nil }
                watches += 1
                elsewhere = (watches, handler)
                record.call("mac.watchElsewhere(\(mask.contains(.keyDown) ? "clicks and keys" : "clicks"))")
                return watches
            },
            stopWatching: { [weak self] watch in
                guard let self, let id = watch as? Int else { return }
                record.call("mac.stopWatching(\(here?.id == id ? "here" : "elsewhere"))")
                if here?.id == id { here = nil }
                if elsewhere?.id == id { elsewhere = nil }
            },
            pointer: { .zero })
    }

    private func shows(_ call: String) {
        record.call(call)
        panelIsShown = true
    }

    func panelIsGone() {
        panelIsShown = false
        if keyboard.place == .panel { keyboard.place = nil }
    }

    private func settingsMac(clock: AppClock, browser: any BrowserOpening) -> SettingsMac {
        SettingsMac(
            activate: { [record] in record.call("app.activate(), asked by Settings") },
            show: { [weak self] in
                self?.settings = $0?.window
                self?.settingsAreOpen = true
                self?.record.call("settings.show()")
            },
            bringForward: { [record, keyboard] _ in
                record.call("settings.bringForward()")
                keyboard.place = .settings
            },
            sheet: Instead { [weak self] in self?.sheetChanges($0, clock: clock, browser: browser) })
    }

    /// The sheet is drawn in a window of its own that no screen shows, at the next rest, for as long as it is asked for and
    /// Settings' window is open. What macOS does with a sheet that a closed window asks for is not known, so none is drawn
    /// then.
    private func sheetChanges(_ asks: Binding<Bool>, clock: AppClock, browser: any BrowserOpening) {
        record.draws("sheet(\(asks.wrappedValue))", in: .settings)
        asksForSheet = asks.wrappedValue ? asks : nil
        drawSheet = { [keyboard, heardStep = presenter.heardStep, flow = flow(of: "Settings' sheet", .sheet), countdown = countdown(in: .sheet)] in
            AnyView(SettingsAddFlowSheet(addFlow: flow).environment(\.appClock, clock).opening(through: browser).environment(\.countdown, countdown)
                // Settings' window hands it to a real sheet, through SwiftUI.
                .environment(\.heardStep, heardStep)
                .modifier(KeyWindow(place: .sheet, keyboard: keyboard)))
        }
    }

    /// Puts the sheet's content in its window, or takes it out.
    func settleSheet() {
        let isDrawn = asksForSheet != nil && settingsAreOpen
        guard isDrawn != (sheet != nil) else { return }
        guard isDrawn else {
            sheet?.contentView = nil
            sheet = nil
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: drawSheet())
        sheet = window
    }

    private func countdown(in place: Place) -> Instead<Bool> {
        Instead { [record] in record.draws("countdown.\($0 ? "starts" : "stops")()", in: place) }
    }

    /// Whether an update waits, asked once the app is at rest. `Updater` asks at each change, in no set order beside the
    /// panel's controller.
    func settleUpdate() {
        let waits = UpdateHold.holds(panelIsOpen: store.isPanelVisible, step: coordinator.activeFlow)
        guard waits != updateWaits else { return }
        updateWaits = waits
        record.call("the runtime's hold: an update \(waits ? "waits" : "may install once QotaFolio is not the active app")")
    }
}

private final class Pages: Sendable {
    private let all = Mutex<[ReturnPage]>([])
    var newest: ReturnPage { all.withLock { $0.last! } }
    func next() -> ReturnPage { all.withLock { $0.append(ReturnPage()); return $0.last! } }
}

/// Where macOS put the batteries, as a scenario with no item sets it.
@MainActor @Observable final class SetPlacement {
    var now = MenuBarPlacement.placed
}

/// Uninstall, at the state the scenario sets.
@MainActor @Observable final class SetUninstall: UninstallPresenting {
    var state = UninstallPresentationState.idle
    func requestConfirmation() {}
    func cancelConfirmation() {}
    func confirmRemoval() {}
    func showApplicationInFinder() {}
    func quitAfterRemoval() {}
}
