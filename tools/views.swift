import AppKit
import Health
import Kit
import Observation
import QotaFolioCore
import QotaFolioModel
import QotaFolioKit
import SwiftUI

// The Health list's views drawn into PNG files, on Macs described here, with no window on screen: the panel's first
// steps and Settings' Health tab, each light and dark. See tools/views for what it writes.

/// A Mac at one moment of being set up, as the Health list reads it.
struct Moment {
    let name: String
    let facts: HealthFacts
}

let sessions = SessionsFact(count: 0, onUnknownAccount: 0, withoutWeek: 0)
let work = AccountFact(name: "Work", provider: "Anthropic", signedIn: true)
let moments = [
    Moment(name: "first-launch", facts: HealthFacts(
        accounts: [], connection: .notConnected, deckIsOn: true, panesAreAllowed: false, paneNames: ["Accessibility"],
        login: .off, sessions: sessions)),
    Moment(name: "one-step-left", facts: HealthFacts(
        accounts: [work], connection: .connected, deckIsOn: true, panesAreAllowed: true, paneNames: ["Accessibility"],
        login: .off, sessions: SessionsFact(count: 2, onUnknownAccount: 0, withoutWeek: 0))),
    Moment(name: "all-set", facts: HealthFacts(
        accounts: [work], connection: .connected, deckIsOn: true, panesAreAllowed: true, paneNames: ["Accessibility"],
        login: .on, sessions: SessionsFact(count: 2, onUnknownAccount: 0, withoutWeek: 0))),
    Moment(name: "broken", facts: HealthFacts(
        accounts: [work, AccountFact(name: "Home", provider: "Anthropic", signedIn: false, reason: "Refresh token not found or invalid")],
        connection: .elsewhere("/Users/Shared/QotaFolio.app"), deckIsOn: false, panesAreAllowed: true, paneNames: ["Accessibility"],
        login: .on, sessions: SessionsFact(count: 3, onUnknownAccount: 1, withoutWeek: 0))),
]

/// The panel's parts that the empty state reads, at a first launch: no account, and nothing at work.
@MainActor @Observable final class NoAccounts: AccountCataloging, AccountsStoring, AddFlowPresenting {
    var accounts: [AccountConfig] = []
    var pendingReservationCount = 0
    var loadState = CatalogLoadState.loaded
    var recoveryAdvisory: CatalogRecoveryAdvisory?
    func setRecoveryAdvisory(_ advisory: CatalogRecoveryAdvisory?) {}
    func reserveAddSlot(name: String, provider: AccountProvider) throws -> QotaFolioModel.AccountID { throw CocoaError(.featureUnsupported) }
    func finalizeAdd(_ pendingID: QotaFolioModel.AccountID, revision: CredentialRevision) throws {}
    func releaseReservation(_ pendingID: QotaFolioModel.AccountID) {}
    func remove(_ id: QotaFolioModel.AccountID) {}
    func rename(_ id: QotaFolioModel.AccountID, to name: String) {}
    func reorder(_ orderedIDs: [QotaFolioModel.AccountID]) {}
    func markConnected(_ id: QotaFolioModel.AccountID, revision: CredentialRevision) {}
    func markNeedsReauthentication(_ id: QotaFolioModel.AccountID, failedRevision: CredentialRevision?) {}
    func recordProviderIdentity(_ identity: ProviderAccountIdentity?, inDoubt: Bool, for id: QotaFolioModel.AccountID) {}
    func drainPendingCommits() async {}

    var snapshots: [QotaFolioModel.AccountID: UsageSnapshot] = [:]
    var pollStatus: [QotaFolioModel.AccountID: AccountPollStatus] = [:]
    var isPanelVisible = true
    var manualRefresh: ManualRefreshActivity?
    var usageUpdates = UsageUpdatesState.running
    var readings: AccountReadings = [:]
    var askings: AccountAskings = [:]
    func start() {}
    func stop() {}
    func reconcile(accounts: [AccountConfig], reauthenticated: [QotaFolioModel.AccountID: CredentialRevision]) {}
    func forgetHistory(_ id: QotaFolioModel.AccountID, after: @escaping @MainActor @Sendable () async -> Void, then: @escaping @MainActor () -> Void) {}
    func setPanelVisible(_ visible: Bool) {}
    func reportWork(on accounts: Set<QotaFolioModel.AccountID>) {}
    func requestRefreshAll() {}
    func requestRefresh(_ id: QotaFolioModel.AccountID) {}

    var activeFlow: AccountFlowPhase?
    var activeFlowProvider: AccountProvider?
    var pendingConnectedAnnouncement: QotaFolioModel.AccountID?
    func consumeConnectedAnnouncement() -> QotaFolioModel.AccountID? { nil }
    var addFlowRefusal: AddFlowRefusal?
    func beginAddFlow() {}
    func submitAdd(name: String, provider: AccountProvider) -> AddFlowRefusal? { nil }
    func beginReauth(_ id: QotaFolioModel.AccountID) -> AccountReconnectRefusal? { nil }
    func cancelActiveFlow(_ reason: FlowDismissalReason) {}
    func acknowledgeFailure() {}
    func retryActiveFlow() {}
    func requestNewDeviceCode() {}
    func reopenAuthorizationBrowser() {}
    func removeAccount(_ id: QotaFolioModel.AccountID) -> AccountRemovalRefusal? { nil }
}

/// The panel's slab, opaque: the glass needs a desktop behind it, and a file has none.
struct Slab<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder let content: Content

    var body: some View {
        let dark = scheme == .dark
        content
            .frame(width: Tokens.Panel.width)
            .background(Tokens.Surface.slabTint(dark: dark, increased: false).color(dark: dark),
                        in: RoundedRectangle(cornerRadius: Tokens.Panel.radius, style: .continuous))
            .padding(24)
    }
}

/// Draws a view into a PNG at its own size, in a window that is never ordered in.
@MainActor func draw<V: View>(_ view: V, dark: Bool, to file: URL) throws {
    let host = NSHostingView(rootView: view.fixedSize())
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.backgroundColor = .windowBackgroundColor
    window.contentView = host
    for _ in 0..<3 {
        host.setFrameSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])!.write(to: file)
}

@MainActor func run(into folder: URL) async throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let domain = "views-tool-\(UUID().uuidString)"
    defer { UserDefaults().removePersistentDomain(forName: domain) }
    let nothing = HealthActions(addAccount: {}, signIn: { _ in }, connectClaudeCode: {}, turnDeckOn: {}, openAccessSettings: {},
                                openAtLogin: {}, openLoginItemsSettings: {})
    for moment in moments {
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        let board = HealthBoard(defaults: defaults, actions: nothing, read: { Health.lines(moment.facts) })
        await board.refresh()
        let lines = board.lines ?? []
        print("\(moment.name): \(HealthLine.summary(of: lines)) First steps: \(board.firstSteps.map(\.id).joined(separator: ", "))")
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            let settings = folder.appending(path: "\(moment.name)-settings-\(look).png")
            try draw(HealthListView(board: board).frame(width: 652, height: 520), dark: dark, to: settings)
            print("  \(settings.path)")
            guard !board.firstSteps.isEmpty else { continue }
            let panel = folder.appending(path: "\(moment.name)-panel-\(look).png")
            if moment.facts.accounts.isEmpty {
                let none = NoAccounts()
                try draw(Slab { VStack(spacing: 0) { EmptyStateView(catalog: none, store: none, addFlow: none, health: board) } },
                         dark: dark, to: panel)
            } else {
                try draw(Slab { FirstStepsView(board: board).padding(Tokens.Panel.padding) }, dark: dark, to: panel)
            }
            print("  \(panel.path)")
        }
    }
}

@main
enum ViewsTool {
    static func main() {
        let folder = URL(filePath: CommandLine.arguments.dropFirst().first ?? NSTemporaryDirectory() + "qf-views")
        MainActor.assumeIsolated { _ = NSApplication.shared.setActivationPolicy(.prohibited) }
        Task { @MainActor in
            do {
                try await run(into: folder)
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("views: \(error)\n".utf8))
                exit(1)
            }
        }
        RunLoop.main.run()
    }
}
