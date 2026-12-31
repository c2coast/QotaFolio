@testable import QotaFolioKit
import Testing

/// What moves when the step of a sign-in changes, as version 1.26.0 did it, but for a sign-in that ends with nobody back from
/// the browser: that one came forward too, until 1.30.0. Those expected values are worked out by hand from where the person
/// is. See `SignInPlaceTests` for where the others are from.
@Suite("What moves when the step of a sign-in changes")
struct SignInMovesTests {
    private let open = PanelNow(isShown: true, canOpen: true, takesKeyboard: true)
    private let away = PanelNow(isShown: false, canOpen: true, takesKeyboard: true)
    private let neverOpened = PanelNow(isShown: false, canOpen: false, takesKeyboard: true)

    private func move(_ before: AccountFlowPhase?, _ now: AccountFlowPhase?, _ place: SignInPlace?, _ panel: PanelNow) -> SignInMove {
        var moves = SignInMoves(from: before)
        return moves.see(now, in: place, panel: panel)
    }

    /// He approved, or refused. The rest are for one who approved and whose sign-in failed before the rule was told of a
    /// step between: the grant was refused or came back short, the Keychain did not take it, or it was for another account.
    private static let afterTheBrowser: [AccountFlowPhase] = [.exchanging, .storing, Steps.refused] + [
        .signIn(.exchangeFailed), .signIn(.scopeNotGranted), .storeFailed, .storageUnavailable, .alreadyConnected(accountName: "Work"),
        .anotherAccount(accountName: "Work", other: .new),
    ].map(AccountFlowPhase.failed)

    @Test("A sign-in that begins with Settings holding it sends the panel away and Settings forward, and one that the panel has moves nothing")
    func begins() {
        for step in Steps.all {
            for panel in [open, away, neverOpened] { #expect(move(nil, step, .settings, panel) == .toSettings) }
            #expect(move(nil, step, .panel, open) == .nothing)
        }
    }

    @Test("When a person comes back from the browser, the place that has the sign-in comes forward", arguments: [Steps.browser, Steps.code], afterTheBrowser)
    func handsBack(_ waiting: AccountFlowPhase, _ after: AccountFlowPhase) {
        #expect(move(waiting, after, .settings, open) == .toSettings)
        #expect(move(waiting, after, .settings, neverOpened) == .toSettings)
        #expect(move(waiting, after, .panel, open) == .toPanel(opens: false, activates: true))
        #expect(move(waiting, after, .panel, away) == .toPanel(opens: true, activates: true))
    }

    @Test("A hand-back to a panel that is away and was never opened from the batteries does nothing, and the refusal waits (`uninstall-asks-while-the-sheet-is-up`)")
    func neverOpenedPanel() {
        #expect(move(Steps.browser, Steps.refused, .panel, neverOpened) == .nothing)
    }

    @Test("With the panel's keyboard switched off by the stage, a hand-back shows the panel and does not activate QotaFolio (`stage-panel-takes-no-keyboard`)")
    func onTheStage() {
        #expect(move(Steps.browser, Steps.refused, .panel, PanelNow(isShown: true, canOpen: true, takesKeyboard: false)) == .toPanel(opens: false, activates: false))
        #expect(move(Steps.browser, .exchanging, .panel, PanelNow(isShown: false, canOpen: true, takesKeyboard: false)) == .toPanel(opens: true, activates: false))
    }

    private func staysWhereItIs(_ waiting: AccountFlowPhase, _ failure: AccountFlowPhase) -> Bool {
        [open, away, neverOpened].allSatisfy { panel in
            move(waiting, failure, .panel, panel) == .nothing && move(waiting, failure, .settings, panel) == .nothing
        }
    }

    /// He walked away from the browser's page, and ten or fifteen minutes later he is at his work in another app.
    @Test("A sign-in that runs out of time with nobody at the browser waits where it is (the `out-of-time` scenarios)", arguments: [Steps.browser, Steps.code])
    func outOfTime(_ waiting: AccountFlowPhase) {
        #expect(staysWhereItIs(waiting, Steps.outOfTime))
    }

    @Test("When the port that the browser goes back to is gone, nobody came back, and the sign-in waits where it is (`panel-listener-stops`)")
    func listenerStops() {
        #expect(staysWhereItIs(Steps.browser, .failed(.signIn(.listenerUnavailable))))
    }

    /// The step before the failure is the code's, so nothing has said that he approved.
    @Test("When an asking about his code gets an answer that says nothing of him, the sign-in fails and waits where it is (`panel-code-asked-after-behind-someone-elses-page`)")
    func outOfReach() {
        #expect(staysWhereItIs(Steps.code, Steps.outOfReach))
    }

    /// The failure is the same as in the test above. The finishing step before it says that he approved.
    @Test("When he approved a code and the answer cannot be read, the panel comes forward once (`panel-approved-code-in-an-answer-nobody-can-read`)")
    func approvedUnreadably() {
        var moves = SignInMoves(from: Steps.code)
        #expect(moves.see(.exchanging, in: .panel, panel: away) == .toPanel(opens: true, activates: true))
        #expect(moves.see(Steps.outOfReach, in: .panel, panel: open) == .nothing)
    }

    /// He left the sign-in on Settings and went to his work, where the time ran out. Then he opens the panel by himself.
    @Test("He opens the panel while a failure that he has not heard waits on Settings, and Settings comes forward (`panel-opened-with-an-unheard-failure-on-settings`)",
          arguments: [Steps.outOfTime, Steps.alreadyAdded])
    func opensOverAnUnheardFailure(_ failure: AccountFlowPhase) {
        #expect(SignInMoves.whenHeOpensThePanel(at: failure, in: .settings, heardOnSettings: nil) == .toSettings)
        #expect(SignInMoves.whenHeOpensThePanel(at: failure, in: .settings, heardOnSettings: Steps.refused) == .toSettings)
    }

    /// He knows of it: he went back to Settings and heard it, and left it there.
    @Test("He opens the panel after he heard the failure on Settings, and it opens (`panel-opened-with-a-heard-failure-on-settings`)")
    func opensOverAHeardFailure() {
        #expect(SignInMoves.whenHeOpensThePanel(at: Steps.outOfTime, in: .settings, heardOnSettings: Steps.outOfTime) == .nothing)
    }

    /// He looks up a number while his sign-in waits on Settings, or the panel has the failure itself and shows it to him.
    @Test("He opens the panel with a sign-in on Settings that has not failed, with one of the panel's own, or with none, and it opens")
    func opensOtherwise() {
        #expect(Steps.live.allSatisfy { SignInMoves.whenHeOpensThePanel(at: $0, in: .settings, heardOnSettings: nil) == .nothing })
        #expect(Steps.all.allSatisfy { SignInMoves.whenHeOpensThePanel(at: $0, in: .panel, heardOnSettings: nil) == .nothing })
        #expect(SignInMoves.whenHeOpensThePanel(at: nil, in: nil, heardOnSettings: nil) == .nothing)
    }

    @Test("No other change moves anything", arguments: [SignInPlace.panel, .settings])
    func nothingElse(_ place: SignInPlace) {
        let others: [(AccountFlowPhase, AccountFlowPhase)] = [
            (.naming, .starting), (.starting, Steps.browser), (.starting, Steps.code), (.starting, Steps.refused), (Steps.code, Steps.code(expiring: 905)),
            (.exchanging, .storing), (.exchanging, Steps.refused), (.storing, Steps.refused), (Steps.refused, .starting), (Steps.browser, .starting),
        ]
        for (before, now) in others { #expect(move(before, now, place, open) == .nothing) }
        #expect(Steps.all.allSatisfy { move($0, nil, nil, open) == .nothing })
    }

    /// The controller tells the rule of a step once the turn is over, so it never sees that the first sign-in ended. Told of
    /// each change, the rule would send Settings forward a second time.
    @Test("\"Add as a new account\" ends one sign-in and begins another in one turn, and nothing moves (`settings-add-as-a-new-account`)")
    func addsAsANewAccount() {
        var moves = SignInMoves(from: .exchanging)
        #expect(moves.see(Steps.refused, in: .settings, panel: away) == .nothing)
        #expect(moves.see(.naming, in: .settings, panel: away) == .nothing)
        #expect(moves.see(nil, in: nil, panel: away) == .nothing)
        #expect(moves.see(.naming, in: .settings, panel: away) == .toSettings)
    }

    @Test("When Uninstall goes idle, Settings has the panel's sign-in and its sheet comes up, the open panel draws the list, and nothing moves (`uninstall-has-settings-and-the-panel-the-sign-in`)")
    func uninstallGoesIdle() {
        #expect(SignInPlace.having(.exchanging, settingsAreOpen: true, uninstallIsIdle: false) == .panel)
        let place = SignInPlace.having(.exchanging, settingsAreOpen: true, uninstallIsIdle: true)
        #expect(place == .settings && SignInPlace.sheetIsAskedFor(.exchanging, uninstallIsIdle: true))
        #expect(panelBody(loadState: .loaded, signInPlace: place, hasAccountPrompt: false, accountCount: 0, visibleAccountCount: 0) == .noAccounts)
        // The next step comes with Settings as its place, and it is no hand-back either.
        var moves = SignInMoves(from: .exchanging)
        #expect(moves.see(.storing, in: place, panel: open) == .nothing)
        #expect(moves.see(nil, in: nil, panel: open) == .nothing)
    }
}
