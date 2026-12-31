/// The sentence a place has spoken last about the sign-in it draws, so that VoiceOver hears of each arrival once.
///
/// It keeps the sentence and not the step. A code can come twice, with a deadline a few seconds further out: that is another
/// step and the same nine characters, and he is not made to hear them again. It keeps the sentence while the panel is away
/// too, so a step he has heard is not said again when the panel opens on it.
///
/// A failure waits until his keyboard is in the place, and is said then. It can come while he is in another app, with the
/// place open behind it: when the time ran out, or when he approved and turned away while the sign-in finished. VoiceOver
/// would say it into that app. A failure that brings the place forward is said at once, because the keyboard comes with it.
/// So a failure that was said is one he has `heard`.
///
/// Every other step is said as it arrives, wherever the keyboard is. It follows on something he pressed here, and the
/// browser's step is said as the browser comes to the front.
nonisolated struct SpokenArrival: Equatable, Sendable {
    private var last: String?
    /// The failed step that is there now, once it was said. `PanelLeaving` asks it.
    private(set) var heard: AccountFlowPhase?

    /// What to say now, or nil. `words` gives a step's sentence, and nil for a step that has none.
    ///
    /// A sign-in that is over clears the sentence even with nobody looking, so that the next one's first step is said.
    mutating func sentence(at step: AccountFlowPhase?, onScreen: Bool, hasKeyboard: Bool, words: (AccountFlowPhase) -> String?) -> String? {
        if heard != step { heard = nil }
        guard let step else {
            last = nil
            return nil
        }
        guard onScreen, let sentence = words(step) else { return nil }
        if case .failed = step {
            guard hasKeyboard else { return nil }
            heard = step
        }
        guard sentence != last else { return nil }
        last = sentence
        return sentence
    }
}

/// The word that an account is connected. The flow gives it once, to the place that asks first.
nonisolated enum ConnectedWord {
    /// Whether Settings asks for the word: its sheet was asked for, and is no more. A Settings that was opened once and
    /// closed asks for the sheet as well (see `SignInPlace.sheetIsAskedFor`), so it asks for the word of a sign-in in the
    /// panel. The panel asks too. When Settings has asked first, the panel finds the word taken and says nothing. SwiftUI
    /// promises no order between the two. This is a fault. A test holds it.
    static func settingsAskForIt(sheetWasAskedFor: Bool, isAskedFor: Bool) -> Bool {
        sheetWasAskedFor && !isAskedFor
    }

    /// What `place` says of an account with this name. The panel says nothing of a hidden account, which it does not show.
    static func sentence(of name: String?, isHidden: Bool, in place: SignInPlace) -> String? {
        guard !isHidden || place == .settings else { return nil }
        return "\(name ?? "Account") connected"
    }
}
