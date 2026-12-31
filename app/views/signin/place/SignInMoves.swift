/// What the panel and Settings do when the step of a sign-in changes.
nonisolated enum SignInMove: Equatable, Sendable {
    case nothing
    /// The panel goes, and then Settings comes forward.
    case toSettings
    /// The panel comes forward. It `opens` first when it was away, and it `activates` QotaFolio unless the stage has switched
    /// off the panel's keyboard.
    case toPanel(opens: Bool, activates: Bool)
}

/// What the panel's controller knows of the panel when a step changes.
nonisolated struct PanelNow: Equatable, Sendable {
    var isShown: Bool
    /// Whether it was opened from the batteries before, which are where it opens again.
    var canOpen: Bool
    /// Whether it takes the keyboard when it shows. The stage switches that off.
    var takesKeyboard: Bool
}

/// The rule of what moves, which compares the step now with the step it saw last. Two changes move something, and one press:
///
/// - A sign-in begins, and Settings has it. The person pressed Add Account in the panel and meets the form on Settings, so
///   the panel leaves, and that is what tells him where it went.
/// - A person comes back from the browser. The page has just told him to return to QotaFolio, and the app has no icon in the
///   Dock to return to. So the place that has the sign-in comes forward. Claude's page sends him back whether he approved or
///   refused. ChatGPT's is known to say only that he approved: no answer to a refusal has been recorded, and a 403 or a 404
///   is read as "not typed yet". No other change may take the keyboard from what he is doing: a sign-in that ends with nobody
///   back, such as one that runs out of time, waits where it is until he looks.
/// - He opens the panel while a failed step waits on Settings and he has not heard it (`whenHeOpensThePanel`).
///
/// It is told of a step after the turn in which it came, and not of each change: "Add as a new account" ends one sign-in
/// and begins another in one turn, and nothing moves for it.
nonisolated struct SignInMoves: Sendable {
    private var last: AccountFlowPhase?

    init(from step: AccountFlowPhase?) { last = step }

    mutating func see(_ step: AccountFlowPhase?, in place: SignInPlace?, panel: PanelNow) -> SignInMove {
        defer { last = step }
        if last == nil, place == .settings { return .toSettings }
        guard Self.someoneCameBack(from: last, to: step) else { return .nothing }
        switch place {
        case .settings: return .toSettings
        case .panel where panel.isShown || panel.canOpen: return .toPanel(opens: !panel.isShown, activates: panel.takesKeyboard)
        case .panel, nil: return .nothing
        }
    }

    /// What moves when he opens the panel, or nothing, and then it opens. A sign-in that failed with nobody back waits on
    /// Settings' sheet, wherever he left that window. The panel would show him his accounts and an Add Account that is dimmed,
    /// with nothing that says why. He has come to QotaFolio by himself, so nothing is taken from what he was doing, and
    /// Settings comes forward in the panel's place. Once he has heard the failure there, the panel opens.
    static func whenHeOpensThePanel(at step: AccountFlowPhase?, in place: SignInPlace?, heardOnSettings: AccountFlowPhase?) -> SignInMove {
        guard case .failed = step, place == .settings, heardOnSettings != step else { return .nothing }
        return .toSettings
    }

    /// Whether a sign-in that waited for the person at the browser goes on, or fails, because he came back from there. A
    /// sign-in that he cancelled has no step, and he cancelled it in the place that he sees.
    private static func someoneCameBack(from before: AccountFlowPhase?, to now: AccountFlowPhase?) -> Bool {
        switch (before, now) {
        case (.waitingInBrowser, .exchanging), (.waitingInBrowser, .storing),
             (.awaitingDeviceCode, .exchanging), (.awaitingDeviceCode, .storing): true
        case (.waitingInBrowser, .failed(let failure)), (.awaitingDeviceCode, .failed(let failure)): failure.someoneCameBack
        default: false
        }
    }
}
