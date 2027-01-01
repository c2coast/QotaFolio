import Health
import Kit
@testable import QotaFolioKit
import SwiftUI
import Testing

/// The panel's real content on accounts made up here, laid out in a view as large as the panel's window, with no window. The
/// height that the slab may have goes through `SlabCeiling`, as in the app, and `show` calls it here, where the app's function
/// that places the window does. With no window the cards and the first steps are laid out, but the scroll view that holds them
/// does not take their height, so nothing scrolls. tools/signin-places has the panel's real window and the app's function: its
/// scenarios on a screen with little room say where an opened card comes to stand, and that the window stays as it was set.
@MainActor final class HeldPanel {
    let ceiling = SlabCeiling()
    let density: CardDensityChoice
    let question = AccountPromptState()
    let accounts: HeldAccounts
    private let hiddenBatteries: Bool
    /// The preferences of this panel, in a folder of its own.
    private let folder = Scratch.place("held-panel")
    private let health: HealthBoard
    private(set) var host: NSHostingView<AnyView>!

    /// `steps` is what the panel's first steps are made from. Without it the panel shows none. No account has a reading.
    init(accounts count: Int, hiddenBatteries: Bool = false, steps: HealthFacts? = nil) async {
        accounts = HeldAccounts(count)
        self.hiddenBatteries = hiddenBatteries
        let defaults = UserDefaults(suiteName: folder.appending(path: "preferences").path)!
        let nothing = HealthActions(addAccount: {}, signIn: { _ in }, connectClaudeCode: {}, turnDeckOn: {}, allowPanes: {}, updateAutomatically: {},
                                    openAtLogin: {}, openLoginItemsSettings: {})
        density = CardDensityChoice(defaults: defaults)
        health = HealthBoard(defaults: defaults, actions: nothing, read: { steps.map(Health.lines) ?? [] })
        await health.refresh()
        host = NSHostingView(rootView: AnyView(
            PanelRoot(catalog: accounts, store: accounts, addFlow: accounts, accountPrompt: question, cardDensity: density,
                      ceiling: ceiling, openSettings: {}, quit: {}, pointer: { .zero }) { [accounts, health] catalog, store, addFlow in
                PanelContentView(catalog: catalog, store: store, addFlow: addFlow, visibility: accounts, health: health, opened: accounts.opened,
                                 menuBarPlacement: { hiddenBatteries ? .hiddenByMenuBarSettings : .placed })
            }))
    }

    func close() { try? FileManager.default.removeItem(at: folder) }

    /// Shows the panel where the slab has this much room, as the app does: the content hears how high the slab may be, and then
    /// the window is set to `window` points and laid out, in the same turn.
    func show(room: Double, window: Double) {
        ceiling.take(PanelLayout.slabHeight(room: room, underTheRow: hiddenBatteries))
        host.frame = CGRect(x: 0, y: 0, width: 472, height: window)
        host.layoutSubtreeIfNeeded()
    }

    /// The least height that a window with this content can have.
    var asks: Double { host.fittingSize.height }

    /// The list, or what scrolls in its place.
    var list: NSScrollView? { views(host).lazy.compactMap { $0 as? NSScrollView }.first }

    /// How high the row about hidden batteries is, laid out alone at the slab's width with the space that the panel leaves round it:
    /// 12 points above it and at its sides.
    static var row: Double {
        NSHostingView(rootView: MenuBarPlacementAdvisoryRow().padding([.horizontal, .top], 12).frame(width: 408)).fittingSize.height
    }

    /// How far under the window's top the middle of each button is. SwiftUI lays a view for the focus ring over each, and it is
    /// known by its type's name alone.
    var buttons: [Double] {
        views(host).filter { "\(type(of: $0))".contains("FocusRing") }.map { $0.convert($0.bounds, to: host).midY }
    }

    /// Whether the middle of the footer's `…` is so far under the window's top. AppKit's button in the well is an odd number of
    /// points high, so its middle is half a point off the well's. A card's menu is in what scrolls, and the footer's is not.
    func footersMenu(isAt middle: Double) throws -> Bool {
        let cards = list?.documentView.map(views) ?? []
        let menu = try #require(views(host).first { $0 is NSPopUpButton && !cards.contains($0) })
        return abs(menu.convert(menu.bounds, to: host).midY - middle) < 1
    }

    /// How many cards have a `…`. Each has one, but a card that is one line.
    var cardMenus: Int { (list?.documentView.map(views) ?? []).count { $0 is NSPopUpButton } }

    private func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
}

/// A list of accounts that work and were never read. Nothing happens to them but what a test sets.
@MainActor @Observable final class HeldAccounts: AccountCataloging, AccountsStoring, AddFlowPresenting, AccountVisibilityControlling {
    let accounts: [Account]
    init(_ count: Int) {
        accounts = (0..<count).map {
            Account(id: AccountID("account-\($0)"), provider: .anthropic, name: "Account \($0 + 1)", order: $0, status: .connected, identity: nil)
        }
    }

    /// The adds under way. A test sets it.
    var pendingReservationCount = 0
    /// What came of reading the list. A test sets it.
    var loadState = CatalogLoadState.loaded
    let recoveryAdvisory: CatalogRecoveryAdvisory? = nil
    func setRecoveryAdvisory(_ advisory: CatalogRecoveryAdvisory?) {}
    func reserveAddSlot(name: String, provider: Provider) throws -> AccountID { throw CocoaError(.featureUnsupported) }
    func finalizeAdd(_ pendingID: AccountID, revision: CredentialRevision) throws {}
    func releaseReservation(_ pendingID: AccountID) {}
    func remove(_ id: AccountID) {}
    func rename(_ id: AccountID, to name: String) {}
    func reorder(_ orderedIDs: [AccountID]) {}
    func markConnected(_ id: AccountID, revision: CredentialRevision) {}
    func markNeedsReauthentication(_ id: AccountID, failedRevision: CredentialRevision?) {}
    func recordProviderIdentity(_ identity: Account.ProviderIdentity?, inDoubt: Bool, for id: AccountID) {}
    func drainPendingCommits() async {}

    var hasAccount: Bool { !accounts.isEmpty }
    /// Whether the panel is open. A test sets it where the store does as the panel comes and goes.
    var isPanelVisible = false
    /// The Refresh that runs or has just ended. A test sets it.
    var manualRefresh: ManualRefreshActivity?
    let readings: AccountReadings = [:]
    let askings: AccountAskings = [:]
    func start() {}
    func stop() {}
    func reconcile(accounts: [Account], reauthenticated: [AccountID: CredentialRevision]) {}
    func forgetHistory(_ id: AccountID, after: @escaping @MainActor @Sendable () async -> Void, then: @escaping @MainActor () -> Void) {}
    func setPanelVisible(_ visible: Bool) {}
    func reportWork(on accounts: Set<AccountID>) {}
    func requestRefreshAll() {}
    func requestRefresh(_ id: AccountID) {}

    /// The card that is open when the panel's list is made. A test sets it.
    var opened: AccountID?
    /// The accounts that the panel does not show. A test sets them.
    var hidden: Set<AccountID> = []
    func isVisible(_ accountID: AccountID) -> Bool { !hidden.contains(accountID) }
    func setVisible(_ visible: Bool, for accountID: AccountID) {}

    /// The step of the sign-in that is open. A test sets it.
    var activeFlow: AccountFlowPhase?
    let activeFlowProvider: Provider? = nil
    let pendingConnectedAnnouncement: AccountID? = nil
    let addFlowRefusal: AddFlowRefusal? = nil
    func consumeConnectedAnnouncement() -> AccountID? { nil }
    func beginAddFlow() {}
    func submitAdd(name: String, provider: Provider) -> AddFlowRefusal? { nil }
    func beginReauth(_ id: AccountID) -> AccountReconnectRefusal? { nil }
    func cancelActiveFlow() {}
    func acknowledgeFailure() {}
    func retryActiveFlow() {}
    func requestNewDeviceCode() {}
    func reopenAuthorizationBrowser() {}
    func removeAccount(_ id: AccountID) -> AccountRemovalRefusal? { nil }
}

/// Lays the view out again and again until what is read of it is what a test waits for and has stopped changing, and gives back
/// what it read last. After ten seconds it gives up, and the test says what stands there. A change of the state is drawn on a later
/// turn of the main loop, and on a curve, and how long that takes is the Mac's business.
@MainActor func settled<Reading: Equatable>(_ host: NSView, _ read: (NSView) -> Reading, when isThere: (Reading) -> Bool) async throws -> Reading {
    let deadline = ContinuousClock.now + .seconds(10)
    var last = read(host)
    while ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(50))
        host.layoutSubtreeIfNeeded()
        let now = read(host)
        if now == last, isThere(now) { return now }
        last = now
    }
    return last
}
