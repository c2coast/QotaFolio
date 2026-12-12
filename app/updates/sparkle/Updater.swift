import AppKit
import Foundation
import Kit
import Observation
import Sparkle

/// Sparkle 2.9.4, as QotaFolio runs it: the one code that imports Sparkle.
///
/// With "Update QotaFolio automatically" on, Sparkle looks for a new version every hour, downloads it and prepares it
/// with no window, and then hands the app the install. The app installs it at the moment `InstallGate` chooses: Sparkle
/// quits the app through its own quit, swaps the bundle and starts the new version. With the switch off, Sparkle does
/// not look at all, and "Check for Updates…" asks with Sparkle's own windows. `Info.plist` holds the hour, the feed,
/// its key and the switch's default, which is on.
///
/// The switch is two flags of Sparkle's: its automatic looks and its automatic download. They agree: at the start,
/// unless both are on, both go off; and when one changes, as the box in Sparkle's own update window changes the
/// download, the other follows it. So no copy looks every hour and then asks with a window.
@MainActor @Observable
public final class Updater: SettingsUpdating {
    public private(set) var updateCheckAvailability: UpdateCheckAvailability = .unavailable

    public var isAutomatic: Bool {
        get { automatic }
        set { agree(newValue) }
    }

    private var automatic: Bool
    @ObservationIgnored private var state: UpdaterState
    @ObservationIgnored private var gate = InstallGate()
    @ObservationIgnored private let controller: SPUStandardUpdaterController
    @ObservationIgnored private let delegate: Delegate
    @ObservationIgnored private var inUse: @MainActor () -> Bool = { false }
    @ObservationIgnored private var watches: [NSKeyValueObservation] = []
    @ObservationIgnored private var notices: [any NSObjectProtocol] = []
    @ObservationIgnored private var started = false

    public init() {
        delegate = Delegate(defaults: .standard)
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: delegate, userDriverDelegate: nil)
        let sparkle = controller.updater
        let automatic = sparkle.automaticallyChecksForUpdates && sparkle.automaticallyDownloadsUpdates
        self.automatic = automatic
        // The rule Sparkle refuses a look by, and the one the Claude Code line reads: the bundle's volume is read-only,
        // as a disk image and the copy macOS translocates a downloaded app to both are.
        var volume = statfs()
        let readOnly = statfs(Bundle.main.bundleURL.path, &volume) != 0 || volume.f_flags & UInt32(MNT_RDONLY) != 0
        state = UpdaterState(readOnly: readOnly, automatic: automatic)
        delegate.updater = self
    }

    /// Starts Sparkle, and watches the person's use of QotaFolio for the install's moment: the panel and a sign-in
    /// through the function it is handed, which an observation tracks, and the app's activation through AppKit's notices.
    ///
    /// It starts through `SPUUpdater.start()`, which throws, and never through the controller's `startUpdater()`,
    /// which shows a modal alert one second later when it fails. A failure is a fault in the bundle, which the
    /// person cannot act on, so the updater keeps Sparkle's words for the Health list and shows nothing.
    public func start(inUse: @escaping @MainActor () -> Bool) {
        guard !started else { return }
        started = true
        self.inUse = inUse
        agree(automatic)
        do {
            try controller.updater.start()
        } catch {
            state.refusal = error.localizedDescription
        }
        let sparkle = controller.updater
        watches = [
            sparkle.observe(\.canCheckForUpdates) { [weak self] _, _ in Task { @MainActor in self?.refresh() } },
            sparkle.observe(\.automaticallyChecksForUpdates) { [weak self] _, _ in
                Task { @MainActor in self?.settle(changed: \.automaticallyChecksForUpdates) }
            },
            sparkle.observe(\.automaticallyDownloadsUpdates) { [weak self] _, _ in
                Task { @MainActor in self?.settle(changed: \.automaticallyDownloadsUpdates) }
            },
        ]
        notices = [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.see() }
            }
        }
        watchUse()
        refresh()
    }

    /// Stops watching. Sparkle keeps whatever it prepared, and installs it at the quit that follows.
    public func stop() {
        guard started else { return }
        started = false
        watches.forEach { $0.invalidate() }
        watches = []
        notices.forEach { NotificationCenter.default.removeObserver($0) }
        notices = []
    }

    /// Whether this copy updates itself now, for the Health list's line.
    public func updating() -> Updating {
        state.updating(at: Date())
    }

    public func checkForUpdates() {
        refresh()
        guard updateCheckAvailability == .ready else { return }
        controller.checkForUpdates(nil)
        refresh()
    }

    // MARK: - What Sparkle tells

    fileprivate func offer(_ install: @escaping () -> Void) {
        // The person's moment as it is now, not as the last notice said it: a panel opened in this turn of the run loop
        // has not been seen yet.
        see()
        gate.offer(install)
    }

    /// A look ended. "No new version" is a look that worked, and so is an install the person cancelled or Sparkle put
    /// off until it may ask for a password: the feed was read. Any other error is a look that failed, with its words.
    fileprivate func looked(_ error: (any Error)?) {
        let failure = (error as NSError?).flatMap { error in
            error.domain == SUSparkleErrorDomain && Self.worked.contains(error.code) ? nil : error.localizedDescription
        }
        state.looked(failing: failure, at: Date())
    }

    private static let worked = Set([SUError.noUpdateError, .installationCanceledError, .installationAuthorizeLaterError].map { Int($0.rawValue) })

    // MARK: - Inside

    private func see() {
        guard started else { return }
        gate.see(inUse: inUse(), appActive: NSApp.isActive)
    }

    private func watchUse() {
        guard started else { return }
        withObservationTracking { _ = inUse() } onChange: { [weak self] in
            Task { @MainActor in self?.watchUse() }
        }
        see()
    }

    /// One of Sparkle's two flags changed. When the two disagree, the one that changed carries the other with it.
    private func settle(changed flag: KeyPath<SPUUpdater, Bool>) {
        let sparkle = controller.updater
        let (checks, downloads) = (sparkle.automaticallyChecksForUpdates, sparkle.automaticallyDownloadsUpdates)
        agree(checks == downloads ? checks : sparkle[keyPath: flag])
    }

    private func agree(_ on: Bool) {
        let sparkle = controller.updater
        if sparkle.automaticallyChecksForUpdates != on { sparkle.automaticallyChecksForUpdates = on }
        if sparkle.automaticallyDownloadsUpdates != on { sparkle.automaticallyDownloadsUpdates = on }
        if automatic != on { automatic = on }
        state.automatic = on
    }

    private func refresh() {
        let now: UpdateCheckAvailability = state.refusal != nil ? .unavailable : controller.updater.canCheckForUpdates ? .ready : .busy
        if updateCheckAvailability != now { updateCheckAvailability = now }
    }
}

/// Sparkle's delegate, which hands the updater what Sparkle tells, and holds the floor below which no build installs.
///
/// The floor is the highest build any feed has offered. A feed that later offers a lower build, even one signed with
/// the release's key, is an old feed served again, and its build is refused. A build number that is not a whole
/// number is refused too, because the release's build numbers are whole numbers above 100.
private final class Delegate: NSObject, SPUUpdaterDelegate {
    private static let floorKey = "update.highestObservedBuild"
    private let defaults: UserDefaults
    weak var updater: Updater?

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    nonisolated enum Refusal: Error {
        case belowFloor(offered: Int, floor: Int)
        case notAWholeNumber
    }

    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        guard let highest = appcast.items.compactMap({ Int($0.versionString) }).max(),
              highest > defaults.integer(forKey: Self.floorKey) else { return }
        defaults.set(highest, forKey: Self.floorKey)
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        guard let offered = Int(item.versionString) else { throw Refusal.notAWholeNumber }
        let floor = defaults.integer(forKey: Self.floorKey)
        guard offered >= floor else { throw Refusal.belowFloor(offered: offered, floor: floor) }
    }

    /// Sparkle prepared a version and hands over its install. Answering yes keeps Sparkle from asking with a window
    /// later: the gate calls the install, and Sparkle installs at a quit in any case.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock install: @escaping () -> Void) -> Bool {
        guard let owner = self.updater else { return false }
        owner.offer(install)
        return true
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        self.updater?.looked(error)
    }
}
