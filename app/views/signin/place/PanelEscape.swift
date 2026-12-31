/// What Escape does in the panel: it answers the sign-in that the panel has, then the question that stands, and with neither it
/// closes the panel. A question stands until it is answered or the panel closes, also where the panel no longer draws it, as when
/// the list can no longer be read: the key then drops a question that nobody sees. The key in any other window is that window's.
nonisolated enum PanelEscape: Equatable, Sendable {
    /// The panel shows a failed step. It is cleared, and the panel stays open.
    case clearsFailure
    /// The panel shows any other step. The sign-in is cancelled, and the panel stays open. While the sign-in is being saved
    /// the coordinator cancels nothing, so the key is taken and nothing happens.
    case cancelsSignIn
    /// The panel asks for an account's new name, or whether to remove it. The question is dropped, and the panel stays open.
    case dropsQuestion
    case closesPanel

    /// A sign-in in the panel is drawn over a question, so it is answered first. One on Settings is not in the panel, and
    /// the key does not reach it.
    static func pressed(place: SignInPlace?, step: AccountFlowPhase?, asksQuestion: Bool) -> PanelEscape {
        guard place == .panel else { return asksQuestion ? .dropsQuestion : .closesPanel }
        if case .failed = step { return .clearsFailure }
        return .cancelsSignIn
    }
}
