import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// The accounts a person hid, from one launch of the app to the next, on the real list and on preferences in the bench's
/// temporary folder.
@MainActor
@Suite("Which accounts are hidden")
struct HiddenAcrossLaunchesTests {
    typealias Presses = AccountPressesTests
    static let (work, home, spare) = (Presses.work, Presses.home, Presses.spare)

    static func controller(_ bench: SignInBench) -> PersistedAccountVisibilityController {
        PersistedAccountVisibilityController(catalog: bench.catalog, defaults: bench.mac.defaults)
    }

    /// What the panel, the batteries and `qota` leave out, by name, as the preferences have it.
    static func kept(_ bench: SignInBench) -> Set<AccountID> { HiddenAccounts.ids(in: bench.mac.defaults) }

    static func shown(_ controller: PersistedAccountVisibilityController) -> [AccountID] {
        [work, home, spare].filter(controller.isVisible)
    }

    @Test("A hidden account is hidden after the next launch, and one that is shown again is shown")
    func acrossALaunch() async throws {
        let first = try await Presses.three()
        let before = Self.controller(first)
        #expect(Self.shown(before) == [Self.work, Self.home, Self.spare])
        before.setVisible(false, for: Self.home)
        before.setVisible(false, for: Self.spare)
        before.setVisible(true, for: Self.spare)

        let second = try await first.relaunched()
        #expect(Self.shown(Self.controller(second)) == [Self.work, Self.spare])
        #expect(Self.kept(second) == [Self.home])
        await second.quit()
    }

    @Test("An account that is removed while the app runs is forgotten, and so is one that was gone before the launch")
    func forgotten() async throws {
        let bench = try await Presses.three()
        HiddenAccounts.store([Self.home, Presses.stranger], in: bench.mac.defaults)
        let controller = Self.controller(bench)
        #expect(Self.kept(bench) == [Self.home])
        #expect(Presses.presses(bench).remove(Self.home) == nil)
        try await bench.until("the removed account is forgotten") { Self.kept(bench).isEmpty }
        #expect(controller.isVisible(Self.home))
        await bench.quit()
    }

    @Test("The last visible account stays, whoever asks, and an account that is not in the list is nothing to hide")
    func oneStays() async throws {
        let bench = try await Presses.three()
        let controller = Self.controller(bench)
        let presses = Presses.presses(bench, hidden: controller)
        for id in [Self.work, Self.spare, Self.home, Presses.stranger] { presses.setShown(false, id) }
        #expect(Self.shown(controller) == [Self.home] && controller.isVisible(Presses.stranger))
        #expect(Self.kept(bench) == [Self.work, Self.spare] && presses.hidingRefusal(of: Self.home) == Presses.onlyVisible)
        await bench.quit()
    }

    /// He hid Work and Spare and then removed Home, the only one he could see.
    @Test("When the last visible account is removed, the first of the list comes back")
    func oneComesBack() async throws {
        let bench = try await Presses.three()
        let controller = Self.controller(bench)
        controller.setVisible(false, for: Self.work)
        controller.setVisible(false, for: Self.spare)
        #expect(Presses.presses(bench).remove(Self.home) == nil)
        try await bench.until("Work is shown again") { controller.isVisible(Self.work) }
        #expect(!controller.isVisible(Self.spare) && Self.kept(bench) == [Self.spare])
        await bench.quit()
    }

    /// Such a launch holds no account, and one more launch may read the list again.
    @Test("A list that could not be read forgets no hidden account")
    func unreadable() async throws {
        let bench = try await Presses.three()
        HiddenAccounts.store([Self.home], in: bench.mac.defaults)
        let catalog = AccountCatalog(recorder: nil)
        await catalog.load()
        let controller = PersistedAccountVisibilityController(catalog: catalog, defaults: bench.mac.defaults)
        #expect(catalog.loadState == .unreadable && catalog.accounts.isEmpty)
        #expect(!controller.isVisible(Self.home) && Self.kept(bench) == [Self.home])
        await bench.quit()
    }

    @Test("Once the app quits, a change of the list changes no hidden account")
    func afterTheQuit() async throws {
        let bench = try await Presses.three()
        let controller = Self.controller(bench)
        controller.setVisible(false, for: Self.home)
        #expect(Presses.presses(bench).remove(Self.home) == nil)
        controller.cancelObservation()
        await bench.settled()
        #expect(Self.kept(bench) == [Self.home])
        await bench.quit()
    }
}
