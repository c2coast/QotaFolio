/// Why the panel leaves the screen.
public nonisolated enum PanelDismissReason: Equatable, Sendable, CaseIterable {
    case outsideApplicationClick
    /// A click in another window of QotaFolio, such as Settings.
    case outsideLocalClick
    /// The batteries, pressed while the panel is open.
    case statusItemToggle
    case escape
    /// Settings opens, or has the sign-in now.
    case supersededBySettings
    case termination
    /// Mission Control, or a change of space. macOS has taken the panel away already.
    case takenByMacOS
}

/// What a way of leaving does to the panel and to the sign-in it shows. No way of leaving cancels a sign-in that is under
/// way.
nonisolated enum PanelLeaving: Equatable, Sendable {
    case stays
    /// The panel stops watching and drops its question. It is then `putAway`, when it is on screen, and last the failed step
    /// it showed is cleared, when it `clearsFailure`, so that nobody sees the step turn into the accounts.
    case goes(putAway: Bool, clearsFailure: Bool)

    /// A click in another app does not put away a panel that has a sign-in: that app is the browser QotaFolio sent the
    /// person to, and the panel holds the code he types there. It holds for the form and for a failed step too, where no
    /// browser is.
    ///
    /// Of the ways of leaving, only the batteries clear a failed step, and only one that the panel showed and that he has
    /// `heard`: its sentence was said, which it is once the panel has the keyboard. A sign-in can fail while he is in another
    /// app, and it is not spoken into that app. So an open panel can hold a failed step that a person who uses VoiceOver knows
    /// nothing of, and he comes back to it by the batteries. That press closes the panel and the step waits, and the next one
    /// shows it and says it. The same holds for one who only saw it, because nothing tells QotaFolio that he looked: he meets
    /// the step once more.
    ///
    /// Escape clears one too and leaves the panel open, by the rule of `PanelEscape`, so none is left when Escape closes the
    /// panel.
    static func by(_ reason: PanelDismissReason, place: SignInPlace?, step: AccountFlowPhase?, heard: AccountFlowPhase?, panelIsShown: Bool) -> PanelLeaving {
        switch reason {
        case .outsideApplicationClick where place == .panel:
            .stays
        case .statusItemToggle:
            .goes(putAway: panelIsShown, clearsFailure: place == .panel && hasFailed(step) && heard == step)
        case .outsideApplicationClick, .outsideLocalClick, .escape, .supersededBySettings, .termination, .takenByMacOS:
            .goes(putAway: panelIsShown, clearsFailure: false)
        }
    }

    private static func hasFailed(_ step: AccountFlowPhase?) -> Bool {
        if case .failed = step { true } else { false }
    }
}
