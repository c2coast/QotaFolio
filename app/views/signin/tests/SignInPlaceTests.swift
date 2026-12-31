@testable import QotaFolioKit
import Testing

/// Which place has the sign-in, what Settings' sheet does and what the panel draws. Each expected value is what version
/// 1.26.0 did, from its code read by hand and from the calls that `tools/signin-places` wrote down of it. A name in
/// backquotes is a scenario of that tool.
@Suite("Where a sign-in shows")
struct SignInPlaceTests {
    @Test("Settings has a sign-in while its window is open and Uninstall is idle, and the panel has it otherwise", arguments: [
        (true, true, .settings), (true, false, .panel), (false, true, .panel), (false, false, .panel),
    ] as [(Bool, Bool, SignInPlace)])
    func who(_ open: Bool, _ idle: Bool, _ place: SignInPlace) {
        #expect(Steps.all.allSatisfy { SignInPlace.having($0, settingsAreOpen: open, uninstallIsIdle: idle) == place })
    }

    @Test("With no sign-in nobody has it, whatever Settings does", arguments: [true, false], [true, false])
    func nobody(_ open: Bool, _ idle: Bool) {
        #expect(SignInPlace.having(nil, settingsAreOpen: open, uninstallIsIdle: idle) == nil)
        #expect(!SignInPlace.sheetIsAskedFor(nil, uninstallIsIdle: idle))
    }

    @Test("Settings asks for the sheet at every step while Uninstall is idle, and at none while it is not")
    func sheet() {
        #expect(Steps.all.allSatisfy { SignInPlace.sheetIsAskedFor($0, uninstallIsIdle: true) })
        #expect(!Steps.all.contains { SignInPlace.sheetIsAskedFor($0, uninstallIsIdle: false) })
    }

    /// A fault, held as it is: the panel draws the sign-in, and a Settings that was opened once and closed asks for its
    /// sheet too, and takes the word "connected" at the end. The flow gives the word once. The panel asks as well, and when
    /// Settings has asked first it says nothing.
    @Test("FAULT: a closed Settings asks for the sheet of a sign-in the panel has, and takes the word at its end (`panel-add-after-settings-was-closed`)")
    func closedSettings() {
        #expect(SignInPlace.having(.storing, settingsAreOpen: false, uninstallIsIdle: true) == .panel)
        let during = SignInPlace.sheetIsAskedFor(.storing, uninstallIsIdle: true)
        let after = SignInPlace.sheetIsAskedFor(nil, uninstallIsIdle: true)
        #expect(during && !after)
        #expect(ConnectedWord.settingsAskForIt(sheetWasAskedFor: during, isAskedFor: after))
    }

    private func drawn(_ list: CatalogLoadState, _ place: SignInPlace?, question: Bool = false, accounts: Int = 0, visible: Int = 0) -> PanelBody {
        panelBody(loadState: list, signInPlace: place, hasAccountPrompt: question, accountCount: accounts, visibleAccountCount: visible)
    }

    @Test("A sign-in that the panel has is drawn over everything, a list that cannot be read too",
          arguments: [CatalogLoadState.loading, .missing, .loaded, .unreadable])
    func panelDrawsTheSignIn(_ list: CatalogLoadState) {
        #expect(drawn(list, .panel) == .addFlow)
        #expect(drawn(list, .panel, question: true, accounts: 2, visible: 2) == .addFlow)
    }

    @Test("With no sign-in of its own the panel draws the list's state, then no account, a question, no visible account, and the cards",
          arguments: [nil, .settings] as [SignInPlace?])
    func panelDrawsTheList(_ place: SignInPlace?) {
        #expect(drawn(.unreadable, place, question: true, accounts: 2, visible: 2) == .catalogUnavailable)
        #expect(drawn(.loading, place, question: true, accounts: 2, visible: 2) == .loading)
        for list in [CatalogLoadState.missing, .loaded] {
            #expect(drawn(list, place, question: true) == .noAccounts)
            #expect(drawn(list, place, question: true, accounts: 2) == .accountPrompt)
            #expect(drawn(list, place, accounts: 2) == .noVisibleAccounts)
            #expect(drawn(list, place, accounts: 2, visible: 1) == .accounts)
        }
    }
}
