import Foundation
import Kit
import Observation
import OSLog
import QotaFolioCore

@MainActor @Observable public final class StatusItemController {
    @ObservationIgnored private let catalog: any AccountCataloging
    @ObservationIgnored private let store: any AccountsStoring
    @ObservationIgnored private let visibility: any AccountVisibilityControlling
    @ObservationIgnored private let scheduler: any CandidacyScheduling
    @ObservationIgnored private let surface: any StatusItemSurface
    /// Which quantity the batteries are drawn to. Nil is the default one, `StripShows.standard`.
    @ObservationIgnored private let stripShows: StripPreferences?

    @ObservationIgnored public weak var panel: (any PanelToggling)? {
        didSet { surface.panel = panel }
    }

    /// Whether macOS actually put the batteries on the menu bar.
    ///
    /// Observed, because the panel draws the sentence that sends the user to System Settings →
    /// Menu Bar. It is also logged once per change, since nothing outside this process can see
    /// where macOS actually put the item.
    public private(set) var menuBarPlacement: MenuBarPlacement = .pending

    /// The strip as the item last drew it.
    public var strip: Strip? { lastStrip }
    @ObservationIgnored private var lastStrip: Strip?
    @ObservationIgnored private var lastAppearance: MenuBarAppearance?
    @ObservationIgnored private var resetWake: (any CandidacyWake)?
    @ObservationIgnored private var resetWakeDeadline: Date?
    @ObservationIgnored private var observationRebuildScheduled = false
    @ObservationIgnored private var isRemoved = false
    @ObservationIgnored private let log = Logger(
        subsystem: AppIdentity.current.bundleID,
        category: "menu-bar"
    )

    public init(
        catalog: any AccountCataloging,
        store: any AccountsStoring,
        visibility: any AccountVisibilityControlling,
        scheduler: any CandidacyScheduling,
        surface: any StatusItemSurface = AppKitStatusItemSurface(),
        stripShows: StripPreferences? = nil
    ) {
        self.catalog = catalog
        self.store = store
        self.visibility = visibility
        self.scheduler = scheduler
        self.surface = surface
        self.stripShows = stripShows

        // The item's window arrives after this initializer returns, so the answer to
        // "did macOS put it on the bar" cannot be read here. The surface says when it can.
        surface.onPlacementChange = { [weak self] in self?.readPlacement() }

        rebuildStrip()
        armObservation()
    }

    public func panelDidBecomeVisible() {
        rebuildStrip()
    }

    /// Shows the panel without a click on the status item.
    ///
    /// The reveal paths use this: a second launch of the app, and the reopen Finder sends when
    /// the user opens an app that is already running. It answers nothing once the status item
    /// has been removed — a quit or an uninstall has taken the anchor away, and a panel with no
    /// status item to hang from is not a surface any user asked for.
    public func showPanel() {
        guard !isRemoved else { return }
        surface.showPanel()
    }

    /// The global shortcut's click: the same toggle the mouse performs on the batteries.
    public func togglePanel() {
        guard !isRemoved else { return }
        surface.togglePanel()
    }

    public func remove() {
        guard !isRemoved else { return }
        isRemoved = true
        cancelWake()
        surface.panel = nil
        surface.onPlacementChange = nil
        panel = nil
        surface.remove()
    }

    public func clearSavedStateAndRemove() {
        guard !isRemoved else { return }
        isRemoved = true
        cancelWake()
        surface.panel = nil
        surface.onPlacementChange = nil
        panel = nil
        surface.clearSavedStateAndRemove()
    }

    private func armObservation() {
        guard !isRemoved else { return }

        withObservationTracking {
            let accounts = catalog.accounts
            _ = accounts.map { visibility.isVisible($0.id) }
            _ = catalog.loadState
            _ = store.readings
            _ = store.askings
            _ = stripShows?.shows
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, !self.isRemoved, !self.observationRebuildScheduled else { return }
                self.observationRebuildScheduled = true
                await Task.yield()
                guard !self.isRemoved else { return }
                self.observationRebuildScheduled = false
                self.rebuildStrip()
                self.armObservation()
            }
        }
    }

    private func rebuildStrip() {
        guard !isRemoved else { return }

        let now = scheduler.now
        let allAccounts = catalog.accounts
        let visibleAccounts = projectedVisibleAccounts(allAccounts, using: visibility)
        let list: Strip.List = switch catalog.loadState {
        case .loading: .loading
        case .unreadable: .unreadable
        case .missing, .loaded: allAccounts.isEmpty ? .empty : .filled
        }
        let words = TimeWords(locale: .autoupdatingCurrent, timeZone: .autoupdatingCurrent, now: now)
        let strip = Strip(
            list,
            visible: visibleAccounts.map {
                AccountNow(Kit.Account($0), readings: store.readings[$0.id] ?? [], asked: store.askings[$0.id], words: words)
            },
            session: (stripShows?.shows ?? .standard) == .session
        )
        let appearance = surface.currentAppearance

        if strip != lastStrip || appearance != lastAppearance {
            surface.apply(strip, appearance: appearance)
            lastStrip = strip
            lastAppearance = appearance
        }

        reconcileWake(nextReset(of: visibleAccounts, from: now))
    }

    /// Whether macOS hosted the item.
    ///
    /// Asked only when the surface says the answer has settled, and never on the app's own
    /// schedule. A frame read while macOS is still placing the item is a coin toss — an
    /// accepted item passes through the refused proxy's exact shape on its way to the bar —
    /// so a rebuild triggered by a poll mid-flight would report a refusal that is not one.
    ///
    /// Logged once per change and never again: a refusal is a standing condition, and a line
    /// per poll about a standing condition is noise the user pays for in disk.
    private func readPlacement() {
        let placement = surface.placement
        guard placement != menuBarPlacement else { return }
        menuBarPlacement = placement
        switch placement {
        case .pending:
            break
        case .placed:
            // The frame this was read from, once per launch. A status item is hosted by
            // Control Center rather than by this app, so no window list outside the process
            // can see it: this line is the only record of where macOS actually put it.
            log.info("Menu-bar item placed. Window \(self.surface.placementDescription, privacy: .public).")
        case .hiddenByMenuBarSettings:
            log.error(
                """
                The menu-bar item was refused by macOS — System Settings > Menu Bar > \
                Allow in the Menu Bar. Window \(self.surface.placementDescription, privacy: .public).
                """
            )
        }
    }

    /// When the strip's words stop being true without another poll: the soonest reset of a limit
    /// an account last read, after which Kit says that limit has reset.
    private func nextReset(of accounts: [AccountConfig], from now: Date) -> Date? {
        accounts.compactMap { store.readings[$0.id]?.last?.reading }
            .flatMap(\.limits)
            .compactMap { $0.resets?.instant }
            .filter { $0 > now }
            .min()
    }

    private func reconcileWake(_ deadline: Date?) {
        guard deadline != resetWakeDeadline else { return }
        cancelWake()

        guard let deadline else { return }
        resetWakeDeadline = deadline
        // Thirty seconds of leeway, so macOS can fold this wake into work it was already
        // doing. This app runs all day: a tolerance-free timer buys its own wake-up every
        // time it fires, and half a minute of drift on a status-item refresh is invisible.
        resetWake = scheduler.schedule(at: deadline, tolerance: 30) { [weak self] in
            guard let self, !self.isRemoved else { return }
            self.resetWake = nil
            self.resetWakeDeadline = nil
            self.rebuildStrip()
        }
    }

    private func cancelWake() {
        resetWake?.cancel()
        resetWake = nil
        resetWakeDeadline = nil
    }
}
