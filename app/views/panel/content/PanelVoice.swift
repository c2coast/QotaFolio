import Kit

/// What the open panel tells VoiceOver of its own accord, and when: that an account is connected, that a Refresh is over, and
/// that the step of a sign-in is gone. What a person's press comes to is said where he presses, and a step's own words by the
/// sign-in's view.
///
/// `PanelContentView` names each moment as it comes, hands over what is true then, and speaks what it is given, in that order.
nonisolated enum PanelVoice {
    /// What can make the panel speak.
    enum Moment: Hashable, Sendable {
        /// The panel's content is made. That is once in a launch, when the panel is first shown.
        case made
        case shown
        case hidden
        /// The word that an account is connected has come, or has been taken.
        case connectedWord(waits: Bool)
        /// The store's Refresh has begun, ended or been forgotten.
        case refresh
        /// The step of the sign-in that is open has changed, or there is none now, or a first one.
        case step(was: Bool, isThere: Bool)
    }

    enum Saying: Hashable, Sendable {
        case layoutChanged
        case sentence(String)
    }

    // MARK: - An account is connected

    /// Whether the panel asks for the word that an account is connected. Whoever asks takes it, so while the panel is away it
    /// does not ask, and a word that comes then waits for the next opening.
    static func asksForConnectedWord(at moment: Moment, isVisible: Bool) -> Bool {
        guard isVisible else { return false }
        return switch moment {
        case .made, .shown, .connectedWord(waits: true): true
        case .hidden, .connectedWord(waits: false), .refresh, .step: false
        }
    }

    /// What is said of the account whose word was taken. The word of a hidden account is taken all the same, and nothing is
    /// said of it.
    static func connected(_ name: String?, isHidden: Bool) -> [Saying] {
        guard let sentence = ConnectedWord.sentence(of: name, isHidden: isHidden, in: .panel) else { return [] }
        return [.layoutChanged, .sentence(sentence)]
    }

    // MARK: - A Refresh is over

    /// The end of the Refresh with this id, and what is said of it.
    struct RefreshEnd: Hashable, Sendable {
        let id: UInt64
        let saying: Saying
    }

    /// The end of a Refresh, when it is said now. It is said once, so `saidLast` is the id of the one said before. `shown` is the
    /// accounts that the panel shows.
    ///
    /// A Refresh that ended while the panel was away is said at the first showing of a launch, which makes the content, and at no
    /// later one, though the store still holds it for some seconds. That is odd. A test holds it.
    static func end(of refresh: ManualRefreshActivity?, at moment: Moment, isVisible: Bool, saidLast: UInt64?, shown: [AccountID]) -> RefreshEnd? {
        guard moment == .made || moment == .refresh, isVisible, case .completed(let id, let read)? = refresh, id != saidLast else { return nil }
        return RefreshEnd(id: id, saying: .sentence(RefreshSentence.after(shown: shown, read: read)))
    }

    // MARK: - A sign-in is over

    /// What is said when the step of a sign-in goes and none comes. It is said whoever had the sign-in, the panel or Settings,
    /// and in the panel it is said beside `connected`, which says "layout changed" as well.
    static func stepWent(at moment: Moment, isVisible: Bool) -> [Saying] {
        isVisible && moment == .step(was: true, isThere: false) ? [.layoutChanged] : []
    }
}
