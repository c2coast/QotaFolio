@testable import QotaFolioKit
import Testing

/// What each way of leaving does to the panel, and what Escape does in it, as version 1.26.0 did it. See `SignInPlaceTests`
/// for where the expected values are from.
@Suite("How the panel is left")
struct PanelLeavingTests {
    private let goes = PanelLeaving.goes(putAway: true, clearsFailure: false)

    private func leaving(_ reason: PanelDismissReason, _ step: AccountFlowPhase?, _ place: SignInPlace?, shown: Bool = true) -> PanelLeaving {
        .by(reason, place: place, step: step, panelIsShown: shown)
    }

    /// The panel stays at the form and at a failed step too, where he is at no browser: he clicks in another window and the
    /// panel is still over it. Whether that is meant is not written anywhere, so it is held as it is.
    @Test("A click in another app leaves a panel with a sign-in where it is, at every step")
    func clickInAnotherApp() {
        #expect(Steps.all.allSatisfy { leaving(.outsideApplicationClick, $0, .panel) == .stays })
    }

    @Test("A click in another app puts away a panel that has no sign-in")
    func clickInAnotherAppElsewise() {
        #expect(leaving(.outsideApplicationClick, nil, nil) == goes)
        #expect(Steps.all.allSatisfy { leaving(.outsideApplicationClick, $0, .settings) == goes })
    }

    /// A form he put away this way greets him the next time he opens the panel. That is a known oddity too.
    @Test("The batteries put the panel away and clear a failed step it showed, and leave any other step as it is")
    func batteries() {
        #expect(leaving(.statusItemToggle, Steps.refused, .panel) == .goes(putAway: true, clearsFailure: true))
        #expect(leaving(.statusItemToggle, Steps.outOfTime, .panel) == .goes(putAway: true, clearsFailure: true))
        #expect(Steps.live.allSatisfy { leaving(.statusItemToggle, $0, .panel) == goes })
        #expect(leaving(.statusItemToggle, nil, nil) == goes)
    }

    @Test("The batteries do not clear a failed step that Settings shows (`panel-over-the-sheet-at-failed`)")
    func batteriesOverTheSheet() {
        #expect(leaving(.statusItemToggle, Steps.refused, .settings) == goes)
    }

    @Test("Every other way puts the panel away and leaves the sign-in, a failed one too",
          arguments: [PanelDismissReason.outsideLocalClick, .supersededBySettings, .termination], [.panel, .settings] as [SignInPlace])
    func others(_ reason: PanelDismissReason, _ place: SignInPlace) {
        #expect(Steps.all.allSatisfy { leaving(reason, $0, place) == goes })
        #expect(leaving(reason, nil, nil) == goes)
    }

    @Test("Mission Control has taken the panel already, so it is not put away, and a failed step stays (`leave-panel-by-mission-control-at-failed`)")
    func missionControl() {
        #expect(leaving(.takenByMacOS, Steps.refused, .panel, shown: false) == .goes(putAway: false, clearsFailure: false))
    }

    @Test("A panel that is away when Settings opens is let go of again, and not put away again (`settings-add-by-code`)")
    func awayAlready() {
        #expect(leaving(.supersededBySettings, .naming, .settings, shown: false) == .goes(putAway: false, clearsFailure: false))
    }

    /// While the sign-in is being saved the coordinator cancels nothing, so Escape is taken there and nothing happens. That
    /// is how it was, and it is the coordinator's to say.
    @Test("Escape clears a failed step in the panel, cancels any other, and never closes a panel with a sign-in",
          arguments: [true, false])
    func escapeAtASignIn(_ question: Bool) {
        #expect(PanelEscape.pressed(place: .panel, step: Steps.refused, asksQuestion: question) == .clearsFailure)
        #expect(PanelEscape.pressed(place: .panel, step: Steps.outOfTime, asksQuestion: question) == .clearsFailure)
        #expect(Steps.live.allSatisfy { PanelEscape.pressed(place: .panel, step: $0, asksQuestion: question) == .cancelsSignIn })
    }

    @Test("With no sign-in in the panel, Escape drops the question it asks, and closes a panel that asks none (`escape-at-a-question-over-the-sheet`)")
    func escapeElsewise() {
        for (place, step) in [(nil, nil)] + Steps.all.map({ (SignInPlace.settings, $0) }) as [(SignInPlace?, AccountFlowPhase?)] {
            #expect(PanelEscape.pressed(place: place, step: step, asksQuestion: true) == .dropsQuestion)
            #expect(PanelEscape.pressed(place: place, step: step, asksQuestion: false) == .closesPanel)
        }
        #expect(leaving(.escape, nil, nil) == goes && leaving(.escape, Steps.refused, .settings) == goes)
    }
}
