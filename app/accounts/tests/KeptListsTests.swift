import Foundation
import Kit
@testable import QotaFolioKit
import Store
import Testing

/// The lists of the preferences that name an account, as a Mac keeps them, against the accounts of a store. The store
/// holds an id in upper case. The muted alerts and the hidden accounts hold it in lower case, and the alerts already
/// shown hold it in upper case. As text the two cases do not meet, so an id left in the case it was read in brings back
/// every alert a person muted and every account he hid, and a shown alert's key in another case shows it again.
///
/// Every key, id and list here is written by hand as the Mac keeps it, and an account's id is the one the catalog read
/// from the store. Each store and each suite is a file in the test's own folder, which goes when the test ends.
@MainActor
@Suite("The lists that name an account")
final class KeptListsTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "kept-lists-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let defaults: UserDefaults

    /// The accounts Work and Home of a store that holds their ids in upper case.
    private let catalog: AccountCatalog
    private var work: Account { catalog.accounts[0] }
    private var home: Account { catalog.accounts[1] }

    init() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: folder.appending(path: "preferences").path)!
        let recorder = try Recorder(file: folder.appending(path: "history.sqlite"))
        try await recorder.setAccounts([
            Kit.Account(id: AccountID("00000000-0000-4000-8000-00000000000A"), provider: .anthropic, name: "Work", order: 0,
                        status: .connected, identity: nil),
            Kit.Account(id: AccountID("00000000-0000-4000-8000-00000000000B"), provider: .anthropic, name: "Home", order: 1,
                        status: .connected, identity: nil),
        ])
        catalog = AccountCatalog(recorder: recorder)
        await catalog.load()
        try #require(catalog.accounts.map(\.name) == ["Work", "Home"])
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    @Test("A muted id kept in lower case mutes the store's account kept in upper case, and no other")
    func theMutedListIsRead() {
        defaults.set(["00000000-0000-4000-8000-00000000000b", "not-an-id"], forKey: "settings.alerts.mutedAccountIDs.v1")
        let preferences = AlertPreferences(defaults: defaults)

        #expect(!preferences.isEnabled(for: home.id))
        #expect(!preferences.enabledBinding(for: home.id).wrappedValue)
        #expect(preferences.isEnabled(for: work.id))
        #expect(preferences.enabledBinding(for: work.id).wrappedValue)
    }

    @Test("A mute is kept in lower case and in order, and an unmute takes out the id the Mac kept")
    func theMutedListIsWritten() {
        let preferences = AlertPreferences(defaults: defaults)
        preferences.setEnabled(false, for: home.id)
        preferences.setEnabled(false, for: work.id)
        #expect(defaults.stringArray(forKey: "settings.alerts.mutedAccountIDs.v1")
            == ["00000000-0000-4000-8000-00000000000a", "00000000-0000-4000-8000-00000000000b"])

        // The next start of the app, on the list as the Mac has it.
        let later = AlertPreferences(defaults: defaults)
        later.setEnabled(true, for: work.id)
        #expect(defaults.stringArray(forKey: "settings.alerts.mutedAccountIDs.v1") == ["00000000-0000-4000-8000-00000000000b"])
        #expect(later.isEnabled(for: work.id) && !later.isEnabled(for: home.id))
    }

    @Test("The master switch is on until it is turned off, is kept under its own key, and silences every account")
    func theMasterSwitch() {
        #expect(AlertPreferences(defaults: defaults).isEnabled)

        defaults.set(false, forKey: "settings.alerts.enabled.v1")
        let preferences = AlertPreferences(defaults: defaults)
        #expect(!preferences.isEnabled && !preferences.isEnabled(for: work.id))

        preferences.isEnabled = true
        #expect(defaults.object(forKey: "settings.alerts.enabled.v1") as? Bool == true)
        #expect(preferences.isEnabled(for: work.id))
    }

    @Test("A hidden id kept in lower case is the store's account kept in upper case, and hiding it writes lower case")
    func theHiddenList() {
        defaults.set(["00000000-0000-4000-8000-00000000000b"], forKey: "settings.accountVisibility.hiddenAccountIDs.v1")
        #expect(HiddenAccounts.ids(in: defaults) == [home.id])

        HiddenAccounts.store([home.id, work.id], in: defaults)
        #expect(defaults.stringArray(forKey: "settings.accountVisibility.hiddenAccountIDs.v1")
            == ["00000000-0000-4000-8000-00000000000a", "00000000-0000-4000-8000-00000000000b"])
    }

    // MARK: - The alerts already shown

    /// 24 November 2025, 16:00 UTC, when the week each account had spent reset.
    private static let reset = Date(timeIntervalSince1970: 1_764_000_000)

    /// The alert that each account's week is back, as the Mac keeps it once it was shown: the account in upper case, no
    /// model, the week, the reset in seconds since 1970, and that the week came back at its reset.
    private static let workIsBack = "back|00000000-0000-4000-8000-00000000000A||week|1764000000|reset"
    private static let homeIsBack = "back|00000000-0000-4000-8000-00000000000B||week|1764000000|reset"

    /// The week spent ten minutes before its reset, and at nothing ten minutes after it, of the store's account.
    private static func backAtItsReset(_ id: String) -> [SentReading] {
        [
            SentReading(account: AccountID(id), at: reset - 600, limits: [.init(kind: .week, used: 100, resets: reset)]),
            SentReading(account: AccountID(id), at: reset + 600, limits: [.init(kind: .week, used: 0, resets: reset + 7 * 86400)]),
        ]
    }

    /// The alerts the app shows, started on the preferences as they stand, when both accounts' weeks are back.
    private func shown() async throws -> [String] {
        let desk = try await Polls.desk(Servers([:]))
        let center = Shown()
        let alerts = AlertDeliverer(store: desk.store, catalog: catalog, preferences: AlertPreferences(defaults: defaults),
                                    center: center, clock: AppClock(saying: Self.reset + 600, at: Date()), defaults: defaults)
        await alerts.deliver(from: [
            work.id: Self.backAtItsReset("00000000-0000-4000-8000-00000000000A"),
            home.id: Self.backAtItsReset("00000000-0000-4000-8000-00000000000B"),
        ])
        _ = try await desk.answered()
        return center.ids.sorted()
    }

    @Test("An account muted in lower case shows no alert, and the other's is kept with its id in upper case")
    func aMutedAccountIsSilent() async throws {
        defaults.set(["00000000-0000-4000-8000-00000000000b"], forKey: "settings.alerts.mutedAccountIDs.v1")
        #expect(try await shown() == [Self.workIsBack])
        #expect(defaults.stringArray(forKey: "alerts.delivered.v1")?.sorted() == [Self.workIsBack, Self.homeIsBack])
    }

    @Test("An alert the Mac keeps as shown, its account in upper case, is not shown again")
    func aShownAlertStaysShown() async throws {
        defaults.set([Self.workIsBack], forKey: "alerts.delivered.v1")
        #expect(try await shown() == [Self.homeIsBack])
    }

    // MARK: - A removed account

    /// A key of version 1.0.0's, whose settings the app carried: the condition, the account, the limit and the time.
    private static func runningOut(_ id: String) -> String { "running-out|\(id)|weekly|1763654401" }
    private static let (runningOutWork, runningOutHome) = (runningOut("00000000-0000-4000-8000-00000000000A"), runningOut("00000000-0000-4000-8000-00000000000B"))
    /// A model whose name is the other account's id does not make the key that account's.
    private static let homeModel = "back|00000000-0000-4000-8000-00000000000B|00000000-0000-4000-8000-00000000000A|week|1764000000|reset"

    private func alerts(_ center: Shown) async throws -> (AlertDeliverer, Desk) {
        let desk = try await Polls.desk(Servers([:]))
        return (AlertDeliverer(store: desk.store, catalog: catalog, preferences: AlertPreferences(defaults: defaults), center: center,
                               clock: AppClock(saying: Self.reset + 600, at: Date()), defaults: defaults), desk)
    }

    @Test("A removed account is in neither list, its alerts are withdrawn by the keys they were shown under, and the other account's entries are as they were")
    func aRemovedAccountIsForgotten() async throws {
        defaults.set(["00000000-0000-4000-8000-00000000000a", "00000000-0000-4000-8000-00000000000b"], forKey: "settings.alerts.mutedAccountIDs.v1")
        defaults.set([Self.runningOutHome, Self.runningOutWork, Self.homeIsBack, Self.workIsBack, Self.homeModel, "no account"], forKey: "alerts.delivered.v1")
        let center = Shown(), (alerts, desk) = try await alerts(center)
        await alerts.forget(work.id)
        #expect(defaults.stringArray(forKey: "settings.alerts.mutedAccountIDs.v1") == ["00000000-0000-4000-8000-00000000000b"])
        #expect(defaults.stringArray(forKey: "alerts.delivered.v1") == [Self.runningOutHome, Self.homeIsBack, Self.homeModel, "no account"])
        #expect(center.withdrawn == [Self.runningOutWork, Self.workIsBack])

        // The deliverer holds the list too, and writes it whole at the next alert it keeps.
        defaults.removeObject(forKey: "alerts.delivered.v1")
        await alerts.deliver(from: [home.id: [
            SentReading(account: home.id, at: Self.reset + 7 * 86400 - 600, limits: [.init(kind: .week, used: 100, resets: Self.reset + 7 * 86400)]),
            SentReading(account: home.id, at: Self.reset + 7 * 86400 + 600, limits: [.init(kind: .week, used: 0, resets: Self.reset + 14 * 86400)]),
        ]])
        #expect(defaults.stringArray(forKey: "alerts.delivered.v1")
            == [Self.runningOutHome, Self.homeIsBack, Self.homeModel, "no account", "back|00000000-0000-4000-8000-00000000000B||week|1764604800|reset"])
        _ = try await desk.answered()
    }

    /// The app keeps the newest 200 keys, and Notification Center keeps an alert until the person clears it.
    @Test("An alert that the system holds and whose key the app no longer keeps is withdrawn with its account, shown or not yet, and no other account's is")
    func anAlertThatOutlastedItsKey() async throws {
        let center = Shown(), (alerts, desk) = try await alerts(center)
        center.holds = [Self.homeModel, Self.workIsBack, "no account", Self.homeIsBack, Self.runningOutWork]
        await alerts.forget(work.id)
        #expect(center.withdrawn == [Self.workIsBack, Self.runningOutWork])
        #expect(center.holds == [Self.homeModel, "no account", Self.homeIsBack])
        _ = try await desk.answered()
    }

    @Test("An account removed while its alert is on its way to the screen has no alert there and no key in the list")
    func removedUnderItsAlert() async throws {
        let center = Shown(), (alerts, desk) = try await alerts(center)
        let work = work
        center.whileShowing = { [catalog] _ in
            catalog.remove(work.id)
            await alerts.forget(work.id)
        }
        await alerts.deliver(from: [work.id: Self.backAtItsReset(work.id.rawValue)])
        #expect(center.ids == [Self.workIsBack] && center.withdrawn == [Self.workIsBack])
        #expect(defaults.stringArray(forKey: "alerts.delivered.v1") == [])
        _ = try await desk.answered()
    }

    /// A muted account's alert is passed over and its key kept, so that an unmute brings no old alert. A removed one's is not.
    @Test("Readings of an account that is removed while the system is asked, or that was muted and is removed, show no alert and add no key", arguments: [false, true])
    func readingsOfARemovedAccount(wasMuted: Bool) async throws {
        if wasMuted { defaults.set(["00000000-0000-4000-8000-00000000000a"], forKey: "settings.alerts.mutedAccountIDs.v1") }
        let center = Shown(), (alerts, desk) = try await alerts(center)
        let work = work
        if wasMuted { catalog.remove(work.id) } else { center.whileAsked = { [catalog] in catalog.remove(work.id) } }
        await alerts.deliver(from: [work.id: Self.backAtItsReset(work.id.rawValue)])
        #expect(center.ids == [])
        #expect(defaults.stringArray(forKey: "alerts.delivered.v1") == nil)
        _ = try await desk.answered()
    }
}

/// A notification centre that may show alerts, and keeps the key of each one in place of a banner, and of each one that was
/// withdrawn. A test can put alerts of an earlier day in it, and do something while it is asked and while it shows an alert.
@MainActor
final class Shown: AlertCenter {
    private(set) var ids: [String] = []
    private(set) var withdrawn: [String] = []
    /// What the system would list. An alert the app has just shown is not in it yet, as macOS may be a moment late.
    var holds: [String] = []
    var whileAsked: () -> Void = {}
    var whileShowing: (String) async -> Void = { _ in }

    func authorization() async -> AlertAuthorization {
        whileAsked()
        return .authorized
    }

    func requestAuthorization() async -> Bool { true }

    func deliver(id: String, body: String) async throws {
        ids.append(id)
        await whileShowing(id)
    }

    func held() async -> [String] { holds }

    func withdraw(ids: [String]) {
        withdrawn += ids
        holds.removeAll(where: ids.contains)
    }
}
