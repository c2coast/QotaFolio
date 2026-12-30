import AppKit
import Health
import Kit
import Observation
import QotaFolioCore
import QotaFolioModel
import QotaFolioKit
import Panes
import SwiftUI

// The Health list's views and Uninstall's screens drawn into PNG files, on Macs described here, with no window on
// screen: the panel's first steps and Settings' Health tab, each light and dark, a press of Connect Claude Code through
// the app's own connection in a scratch home, Uninstall's confirmation and end, and Settings' Updates tab. The pictures on a recording are in
// views-sets.swift. See tools/views for what it writes.

/// A Mac at one moment of being set up, as the Health list reads it.
struct Moment {
    let name: String
    let facts: HealthFacts
}

let sessions = SessionsFact(count: 0, onUnknownAccount: 0, withoutWeek: 0)
let work = AccountFact(id: Kit.AccountID("work"), name: "Work", provider: "Anthropic", signedIn: true)
let moments = [
    Moment(name: "first-launch", facts: HealthFacts(
        accounts: [], connection: .notConnected, deckIsOn: true, panesAreAllowed: false, paneNames: ["Accessibility"],
        updating: .automatic, login: .off, sessions: sessions)),
    Moment(name: "one-step-left", facts: HealthFacts(
        accounts: [work], connection: .connected, deckIsOn: true, panesAreAllowed: true, paneNames: ["Accessibility"],
        updating: .off, login: .off, sessions: SessionsFact(count: 2, onUnknownAccount: 0, withoutWeek: 0))),
    Moment(name: "all-set", facts: HealthFacts(
        accounts: [work], connection: .connected, deckIsOn: true, panesAreAllowed: true, paneNames: ["Accessibility"],
        updating: .automatic, login: .on, sessions: SessionsFact(count: 2, onUnknownAccount: 0, withoutWeek: 0))),
    Moment(name: "read-only", facts: HealthFacts(
        accounts: [], connection: .readOnly, deckIsOn: true, panesAreAllowed: false, paneNames: ["Accessibility"],
        updating: .readOnly, login: .off, sessions: sessions)),
    Moment(name: "broken", facts: HealthFacts(
        accounts: [work, AccountFact(id: Kit.AccountID("home"), name: "Home", provider: "Anthropic", signedIn: false, reason: "Refresh token not found or invalid")],
        connection: .elsewhere("/Users/Shared/QotaFolio.app"), deckIsOn: false, panesAreAllowed: true, paneNames: ["Accessibility"],
        updating: .failing("The update feed did not answer."), login: .on, sessions: SessionsFact(count: 3, onUnknownAccount: 1, withoutWeek: 0))),
    Moment(name: "not-the-release", facts: HealthFacts(
        accounts: [work], connection: .connected, deckIsOn: true, panesAreAllowed: false, panesMayAsk: false,
        paneNames: ["Accessibility"], login: .on, sessions: SessionsFact(count: 1, onUnknownAccount: 0, withoutWeek: 0))),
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

    var hasAccount = false
    var isPanelVisible = true
    var manualRefresh: ManualRefreshActivity?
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

/// The panel's slab, opaque: the glass needs a desktop behind it, and these pictures have none.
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

/// Draws a view into a PNG at its own size, in a window that is never ordered in, and says whether it wrote the file.
/// With `toEnd`, it scrolls each scroll view in the view to its end, and writes the file only when one of them holds
/// more than it shows.
@MainActor @discardableResult func draw<V: View>(_ view: V, dark: Bool, to file: URL, toEnd: Bool = false) throws -> Bool {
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
    if toEnd {
        let scrolled = scrollViews(in: host).filter { scroll in
            guard let document = scroll.documentView else { return false }
            let hidden = document.frame.height - scroll.contentView.bounds.height
            guard hidden > 1 else { return false }
            document.scroll(NSPoint(x: 0, y: document.isFlipped ? hidden : 0))
            return true
        }
        guard !scrolled.isEmpty else { return false }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])!.write(to: file)
    return true
}

@MainActor func scrollViews(in view: NSView) -> [NSScrollView] {
    view.subviews.flatMap { ($0 as? NSScrollView).map { [$0] } ?? scrollViews(in: $0) }
}

/// Settings' Health tab as its window shows it: in a tab view, at the size `SettingsView` gives the window's content.
@MainActor func settingsTab(_ board: HealthBoard) -> some View {
    TabView { HealthListView(board: board).tabItem { Label("Health", systemImage: "stethoscope") } }
        .scenePadding()
        .frame(width: 700, height: 520)
        .background(Color(nsColor: .windowBackgroundColor))
}

@MainActor let nothing = HealthActions(addAccount: {}, signIn: { _ in }, connectClaudeCode: {}, turnDeckOn: {}, allowPanes: {},
                            updateAutomatically: {}, openAtLogin: {}, openLoginItemsSettings: {})

/// Draws a board's Settings tab and, while it has first steps, its panel, light and dark.
@MainActor func drawBoard(_ board: HealthBoard, name: String, accounts: Bool, into folder: URL) throws {
    let lines = board.lines ?? []
    print("\(name): \(HealthLine.summary(of: lines)) First steps: \(board.firstSteps.map(\.id).joined(separator: ", "))")
    for dark in [false, true] {
        let look = dark ? "dark" : "light"
        let settings = folder.appending(path: "\(name)-settings-\(look).png")
        try draw(settingsTab(board), dark: dark, to: settings)
        print("  \(settings.path)")
        // The tab's list scrolls when its lines are more than the window shows, and then its end is drawn too.
        let end = folder.appending(path: "\(name)-settings-end-\(look).png")
        if try draw(settingsTab(board), dark: dark, to: end, toEnd: true) { print("  \(end.path)") }
        guard !board.firstSteps.isEmpty else { continue }
        let panel = folder.appending(path: "\(name)-panel-\(look).png")
        if !accounts {
            let none = NoAccounts()
            try draw(Slab { VStack(spacing: 0) { EmptyStateView(catalog: none, store: none, addFlow: none, health: board) } },
                     dark: dark, to: panel)
        } else {
            try draw(Slab { FirstStepsView(board: board).padding(Tokens.Panel.padding) }, dark: dark, to: panel)
        }
        print("  \(panel.path)")
    }
}

/// A first launch whose person presses Connect Claude Code, through the app's own connection and host in a scratch
/// home, as `AppContainer` wires them. `writable` false makes `~/.claude/skills` a folder he cannot write in.
@MainActor func pressConnect(name: String, writable: Bool, defaults: UserDefaults, into folder: URL) async throws {
    let scratch = Scratch.folder.appending(path: name)
    let home = scratch.appending(path: "home"), app = scratch.appending(path: "Applications/QotaFolio.app")
    let skills = home.appending(path: ".claude/skills")
    try FileManager.default.createDirectory(at: skills, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: app.appending(path: "Contents/Resources/Plugin"), withIntermediateDirectories: true)
    if !writable { try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: skills.path) }
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: skills.path) }
    let connection = ClaudeCodeConnection(app: app, home: home)
    let host = HealthHost(version: "1.13.0", accounts: { [] }, newestReadings: { [] }, refusal: { _ in nil }, deckIsOn: { true },
                          claudeCode: { connection.reading() }, updating: { .automatic }, login: { .off }, panesAreAllowed: { false },
                          paneNames: ["Accessibility"])
    let board = HealthBoard(defaults: defaults, actions: nothing)
    board.attach(read: { host.lines(weeks: []) }, connectClaudeCode: { connection.connect() })
    await board.refresh()
    guard let line = board.lines?.first(where: { $0.part == .claudeCode }) else { throw CocoaError(.featureUnsupported) }
    await board.press(line)
    try drawBoard(board, name: name, accounts: false, into: folder)
}

/// Uninstall as the views read it, held at one state.
@MainActor @Observable final class HeldUninstall: UninstallPresenting {
    let state: UninstallPresentationState
    init(_ state: UninstallPresentationState) { self.state = state }
    func requestConfirmation() {}
    func cancelConfirmation() {}
    func confirmRemoval() {}
    func showApplicationInFinder() {}
    func quitAfterRemoval() {}
}

/// Uninstall's confirmation, as its sheet shows it, and its end in Settings' General tab: everything went, one thing
/// left, and two.
@MainActor func drawUninstall(into folder: URL) throws {
    let ends: [(String, [UninstallStep])] = [
        ("uninstall-done", []),
        ("uninstall-left-access", [.accessibilityEntryRemoved]),
        ("uninstall-left-two", [.accessibilityEntryRemoved, .appMovedToTrash]),
    ]
    let release = AppIdentity.productionBundleID
    print("uninstall:")
    for dark in [false, true] {
        let look = dark ? "dark" : "light"
        let sheet = folder.appending(path: "uninstall-confirm-\(look).png")
        // A sheet and a tab draw on the window's own background, which a file has not, so it is drawn behind them.
        try draw(UninstallConfirmation(uninstall: HeldUninstall(.confirmation)).background(Color(nsColor: .windowBackgroundColor)),
                 dark: dark, to: sheet)
        print("  \(sheet.path)")
        for (name, problems) in ends {
            let end = folder.appending(path: "\(name)-\(look).png")
            try draw(UninstallFinished(problems: problems, uninstall: HeldUninstall(.finished(problems: problems)), openLoginItems: {},
                                       identifier: release)
                        .frame(width: 652, alignment: .topLeading)
                        .background(Color(nsColor: .windowBackgroundColor)),
                     dark: dark, to: end)
            print("  \(end.path)")
        }
    }
}

/// The updater as Settings' Updates tab reads it, held at one state.
@MainActor @Observable final class HeldUpdater: SettingsUpdating {
    let updateCheckAvailability: UpdateCheckAvailability
    var isAutomatic: Bool
    init(_ availability: UpdateCheckAvailability, automatic: Bool) { (updateCheckAvailability, isAutomatic) = (availability, automatic) }
    func checkForUpdates() {}
}

/// Settings' Updates tab as its window shows it: the switch on, as it is by default, and off; an updater that did not
/// start; and a development build, which has none.
@MainActor func drawUpdates(into folder: URL) throws {
    let states: [(String, UpdateCheckAvailability, Bool)] = [
        ("updates-on", .ready, true), ("updates-off", .ready, false),
        ("updates-unavailable", .unavailable, false), ("updates-development", .notInThisBuild, false),
    ]
    print("updates:")
    for dark in [false, true] {
        for (name, availability, automatic) in states {
            let file = folder.appending(path: "\(name)-\(dark ? "dark" : "light").png")
            let tab = TabView { SettingsUpdatesSection(updater: HeldUpdater(availability, automatic: automatic))
                .tabItem { Label("Updates", systemImage: "arrow.triangle.2.circlepath") } }
            try draw(tab.scenePadding().frame(width: 700, height: 260).background(Color(nsColor: .windowBackgroundColor)), dark: dark, to: file)
            print("  \(file.path)")
        }
    }
}

@MainActor func run(into folder: URL) async throws {
    // Preferences named by a path are kept at that path, and by a word in ~/Library/Preferences, where they stay.
    func fresh() -> UserDefaults { UserDefaults(suiteName: Scratch.folder.appending(path: UUID().uuidString).path)! }
    for moment in moments {
        let board = HealthBoard(defaults: fresh(), actions: nothing, read: { Health.lines(moment.facts) })
        await board.refresh()
        try drawBoard(board, name: moment.name, accounts: !moment.facts.accounts.isEmpty, into: folder)
    }
    try await pressConnect(name: "connect-pressed", writable: true, defaults: fresh(), into: folder)
    try await pressConnect(name: "connect-failed", writable: false, defaults: fresh(), into: folder)
    try drawUninstall(into: folder)
    try drawUpdates(into: folder)
}

/// What the pictures would take from this Mac and from the folder the tool was built in, held for this process alone, so
/// that a mouse plugged in or moved, another display, another accent colour or another worktree changes no picture. The
/// pointer and the display are held by what macOS 27.2 does inside. After a new macOS, draw a set with the probe of
/// https://github.com/c2coast/QotaFolio/pull/43#issuecomment-8202436860 and one without it. No picture may differ.
enum HeldMac {
    static func hold() {
        let settings: [String: Any] = ["AppleShowScrollBars": "WhenScrolling", "AppleAccentColor": 4, "AppleLocale": "en_GB", "NSGlassTintAmount": 0.5]
        UserDefaults.standard.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
        object_setClass(Bundle.main, InstalledBundle.self)
        // The General tab asks macOS itself whether it may read iTerm2's panes, and macOS answers for the terminal that ran
        // the tool. The Mac of a recording is set up, so the answer is the one `Launched` gives the Health list.
        PaneAccess.held = true
        holdPointer()
        holdDisplay()
    }

    /// The pointer, held where no window of the tool reaches. AppKit lights the control under the pointer in a window that
    /// no screen shows too, and such a window lies at the bottom left of the main screen, so a person's pointer there lit a
    /// tab or the title bar's buttons. In AppKit's code on macOS 27.2, all that lights a control asks this one method for the
    /// pointer. A picture with a control lit as if under the pointer says that a later macOS asks elsewhere.
    private static func holdPointer() {
        let away: @convention(block) (AnyObject) -> NSPoint = { _ in NSPoint(x: -100_000, y: -100_000) }
        method_setImplementation(class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.mouseLocation))!, imp_implementationWithBlock(away))
    }

    /// The display, held at two pixels a point and sRGB's colours. A window that no screen shows takes both from the main
    /// display, and a person may change that in the middle of a run. The window and its screen say the same here: where the
    /// window alone said two, a tab bar came out in another size.
    private static func holdDisplay() {
        let scale: @convention(block) (AnyObject) -> CGFloat = { _ in Paint.scale }
        let colours: @convention(block) (AnyObject) -> NSColorSpace? = { _ in .sRGB }
        for held in [NSWindow.self, NSScreen.self] as [AnyClass] {
            method_setImplementation(class_getInstanceMethod(held, #selector(getter: NSWindow.backingScaleFactor))!, imp_implementationWithBlock(scale))
            method_setImplementation(class_getInstanceMethod(held, #selector(getter: NSWindow.colorSpace))!, imp_implementationWithBlock(colours))
        }
    }

    /// The tool's bundle, which says it is where a person has the app: the General tab shows that path.
    private final class InstalledBundle: Bundle, @unchecked Sendable {
        override var bundleURL: URL { URL(filePath: "/Applications/QotaFolio.app", directoryHint: .isDirectory) }
    }
}

/// A command the tool does not know, and what is wrong with it.
struct Usage: Error, CustomStringConvertible {
    let says: String
    var description: String { says }
}

/// The run's scratch folder. It goes when the run ends, and when a person or a script stops it.
enum Scratch {
    static let folder = FileManager.default.temporaryDirectory.appending(path: "qf-views-\(UUID().uuidString)")
    private static let stops = [SIGINT, SIGTERM, SIGHUP].map { stop in
        signal(stop, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: stop, queue: .global())
        source.setEventHandler { leave(128 + stop) }
        return source
    }

    static func make() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        stops.forEach { $0.resume() }
    }

    static func leave(_ status: Int32) -> Never {
        try? FileManager.default.removeItem(at: folder)
        exit(status)
    }
}

@main
enum ViewsTool {
    /// The panel's two flags, taken out of the arguments wherever they stand.
    private static func form(from arguments: inout [String]) throws -> PanelForm {
        var form = PanelForm()
        if let at = arguments.firstIndex(of: "--compact") {
            arguments.remove(at: at)
            form.density = .compact
        }
        if let at = arguments.firstIndex(of: "--open") {
            guard arguments.indices.contains(at + 1), let n = Int(arguments[at + 1]), n > 0 else { throw Usage(says: "--open takes a card's number, from 1") }
            arguments.removeSubrange(at...(at + 1))
            form.opened = n
        }
        if let unknown = arguments.first(where: { $0.hasPrefix("--") }) { throw Usage(says: "there is no flag \(unknown)") }
        if form.name != PanelForm().name, arguments.first != PictureSet.panel.rawValue { throw Usage(says: "--compact and --open are for the set panel") }
        return form
    }

    static func main() {
        var arguments = Array(CommandLine.arguments.dropFirst())
        let form: PanelForm
        do { form = try self.form(from: &arguments) } catch {
            FileHandle.standardError.write(Data("views: \(error)\n".utf8))
            exit(64)
        }
        let sets = arguments.first == "all" ? PictureSet.allCases : arguments.first.flatMap(PictureSet.init).map { [$0] }
        let folder = URL(filePath: arguments.dropFirst(sets == nil ? 0 : 2).first ?? NSTemporaryDirectory() + "qf-views")
        HeldMac.hold()
        MainActor.assumeIsolated { _ = NSApplication.shared.setActivationPolicy(.prohibited) }
        Task { @MainActor [arguments] in
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Scratch.make()
                if let sets, arguments.count > 1 {
                    try await draw(sets, recording: URL(filePath: arguments[1]), form: form, into: folder)
                } else {
                    try await run(into: folder)
                }
                Scratch.leave(0)
            } catch {
                FileHandle.standardError.write(Data("views: \(error)\n".utf8))
                Scratch.leave(1)
            }
        }
        RunLoop.main.run()
    }
}
