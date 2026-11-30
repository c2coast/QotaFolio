#if DEBUG
import Foundation
import Observation
import QotaFolioCore
import SwiftUI

/// The stage's stand-ins for the parts of the Mac the app reaches beside the network and the
/// Keychain: the browser, the notification centre, the screen probe, the login item and the updater.
/// None touches anything of the Mac's. The browser, the notification centre and the updater say what
/// they were asked, a `QF_` line on the stage's output.

/// The browser: every page the app opens, said and not opened.
public nonisolated struct PrintingBrowser: BrowserOpening {
    private let say: @Sendable (String) -> Void

    public init(say: @escaping @Sendable (String) -> Void) {
        self.say = say
    }

    public func open(_ url: URL) async -> Bool {
        say("QF_BROWSER \(url.absoluteString)")
        return true
    }
}

/// The notification centre: alerts are allowed, and each one is said, not shown.
@MainActor public final class PrintingAlertCenter: AlertCenter {
    private let say: @Sendable (String) -> Void

    public init(say: @escaping @Sendable (String) -> Void) {
        self.say = say
    }

    public func authorization() async -> AlertAuthorization { .authorized }

    public func requestAuthorization() async -> Bool { true }

    public func deliver(id: String, body: String) async throws {
        say("QF_ALERT \(id) \(body)")
    }
}

/// The screen probe: a Mac that can tell, and whose screen nobody watches, unless the stage is told
/// otherwise.
@MainActor public final class StageScreenProbe: ScreenWatcherProbing {
    public let isAvailable: Bool
    private let watched: Bool

    public init(isAvailable: Bool, watched: Bool) {
        (self.isAvailable, self.watched) = (isAvailable, watched)
    }

    public func isScreenWatched() -> Bool { watched }
}

/// The login item: off, and a switch that changes nothing of the Mac's.
@MainActor @Observable public final class StageLoginItem: LoginAtStartupControlling {
    public var status: LoginAtStartupStatus = .disabled
    public var failureMessage: String?

    public init() {}

    public func enabledBinding() -> Binding<Bool> {
        Binding(get: { self.status == .enabled }, set: { self.status = $0 ? .enabled : .disabled })
    }

    public func refresh() {}

    public func openLoginItemsSettings() {}
}

/// The updater: ready, and a check that is said and asks no server.
@MainActor @Observable public final class StageUpdater: SettingsUpdating {
    public var updateCheckAvailability: UpdateCheckAvailability = .ready
    public private(set) var automaticallyChecksForUpdates = true
    public private(set) var automaticallyDownloadsUpdates = false
    @ObservationIgnored private let say: @Sendable (String) -> Void

    public init(say: @escaping @Sendable (String) -> Void) {
        self.say = say
    }

    public func checksBinding() -> Binding<Bool> {
        Binding(get: { self.automaticallyChecksForUpdates }, set: { self.automaticallyChecksForUpdates = $0 })
    }

    public func downloadsBinding() -> Binding<Bool> {
        Binding(get: { self.automaticallyDownloadsUpdates }, set: { self.automaticallyDownloadsUpdates = $0 })
    }

    public func checkForUpdates() {
        say("QF_UPDATE_CHECK")
    }
}
#endif
