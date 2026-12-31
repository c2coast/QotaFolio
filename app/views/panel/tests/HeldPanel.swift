import Foundation
import Health
import Kit
@testable import QotaFolioKit
import SwiftUI
import Testing

/// The panel's real content on accounts made up here, laid out in a view as large as the panel's window, with no window. The
/// height that the slab may have goes through `SlabCeiling`, as in the app. With no window the list lays out no card and does not
/// scroll: a scenario of tools/signin-places, on the panel's real window, says where an opened card comes to stand.
@MainActor final class HeldPanel {
    let ceiling = SlabCeiling()
    let question = AccountPromptState()
    let accounts: HeldAccounts
    private let defaults: UserDefaults
    private let suite = FileManager.default.temporaryDirectory.appending(path: "held-panel-\(UUID().uuidString)")
    private let health: HealthBoard
    private var host: NSHostingView<AnyView>!

    /// `steps` are the first steps that the panel still shows. None has an account that was read.
    init(accounts count: Int, hiddenBatteries: Bool = false, steps: HealthFacts? = nil) async {
        accounts = HeldAccounts(count)
        defaults = UserDefaults(suiteName: suite.path)!
        let nothing = HealthActions(addAccount: {}, signIn: { _ in }, connectClaudeCode: {}, turnDeckOn: {}, allowPanes: {}, updateAutomatically: {},
                                    openAtLogin: {}, openLoginItemsSettings: {})
        health = HealthBoard(defaults: defaults, actions: nothing, read: { steps.map(Health.lines) ?? [] })
        await health.refresh()
        host = NSHostingView(rootView: AnyView(
            PanelRoot(catalog: accounts, store: accounts, addFlow: accounts, accountPrompt: question, cardDensity: CardDensityChoice(defaults: defaults),
                      ceiling: ceiling, openSettings: {}) { [accounts, health] catalog, store, addFlow in
                PanelContentView(catalog: catalog, store: store, addFlow: addFlow, visibility: accounts, health: health,
                                 menuBarPlacement: { hiddenBatteries ? .hiddenByMenuBarSettings : .placed })
            }))
    }

    func close() { try? FileManager.default.removeItem(at: suite) }

    /// Shows the panel where the slab has this much room, as the app does: the content hears how high the slab may be, and then
    /// the window is set to `window` points and laid out, in the same turn.
    func show(room: Double, window: Double) {
        _ = ceiling.fit(room: room)
        host.frame = CGRect(x: 0, y: 0, width: 468, height: window)
        host.layoutSubtreeIfNeeded()
    }

    /// The least height that a window with this content can have.
    var asks: Double { host.fittingSize.height }

    /// The list, or what scrolls in its place.
    var list: NSScrollView? { views(host).lazy.compactMap { $0 as? NSScrollView }.first }

    /// Whether the middle of the footer's `…` is so far under the window's top. AppKit's button in the well is an odd number of
    /// points high, so its middle is half a point off the well's. A card's menu is in what scrolls, and the footer's is not.
    func footersMenu(isAt middle: Double) throws -> Bool {
        let cards = list?.documentView.map(views) ?? []
        let menu = try #require(views(host).first { $0 is NSPopUpButton && !cards.contains($0) })
        return abs(menu.convert(menu.bounds, to: host).midY - middle) < 1
    }

    private func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
}

/// A list of accounts that work and were never read, and nothing that happens to them.
@MainActor @Observable final class HeldAccounts: AccountCataloging, AccountsStoring, AddFlowPresenting, AccountVisibilityControlling {
    let accounts: [Account]
    init(_ count: Int) {
        accounts = (0..<count).map {
            Account(id: AccountID("account-\($0)"), provider: .anthropic, name: "Account \($0 + 1)", order: $0, status: .connected, identity: nil)
        }
    }

    let pendingReservationCount = 0
    let loadState = CatalogLoadState.loaded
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
    let isPanelVisible = false
    let manualRefresh: ManualRefreshActivity? = nil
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

    func isVisible(_ accountID: AccountID) -> Bool { true }
    func setVisible(_ visible: Bool, for accountID: AccountID) {}

    let activeFlow: AccountFlowPhase? = nil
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
