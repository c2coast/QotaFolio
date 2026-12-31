import Kit

/// What an account's card shows, for each face it can have and each standing that Kit gives the account. `AccountCard` draws
/// it, and lays out by the face alone. It words nothing but the hint: every sentence is Kit's.
/// A card on any face also shows why its Reconnect did not start, which `AccountCard` has from `AccountPromptState` and not from here.
///
/// A line has the mark, the name, a note and one thing at its end. The other two faces have the mark, the name, the plan and
/// the note, then the rows, and what the standing says above the rows or under them. An opened card has the week, the plan and
/// the money after that.
nonisolated struct CardParts: Sendable {
    let now: AccountNow
    let face: CardFace

    init(_ now: AccountNow, on face: CardFace) {
        (self.now, self.face) = (now, face)
    }

    // MARK: - The header, on every face

    /// The mark is paler while a limit over every model is spent. It goes by the reading alone. The note goes by the standing
    /// too, so an account that is spent and needs a sign-in has a pale mark and no "Back at".
    var markIsPaler: Bool { now.reading?.usedUp != nil }

    /// What stands beside the name, or on the other two faces at the header's end.
    var note: AccountNow.Note? { face == .line ? now.lineNote : now.note }

    /// The plan beside the name. A line has no room for it.
    var plan: String? { face == .line ? nil : now.plan }

    /// Whether the `…` stands on the card. On a line its items are VoiceOver's actions instead.
    var hasMenu: Bool { face != .line }

    // MARK: - A line's end

    /// The one thing at a line's end.
    enum End: Hashable, Sendable {
        /// The bar and percent of the line's limit, and the limit's name where it is not the week.
        case gauge(AccountNow.Row, word: String?)
        /// The account waits for its first reading.
        case spinner
        case sentence(String)
        /// What a person can do about the standing. It takes the bar's place, so the last numbers are not on the line.
        case button(AccountNow.Step)
    }

    /// None on the other two faces.
    var end: End? {
        guard face == .line else { return nil }
        if let step = now.step { return .button(step) }
        if let row = now.lineRow { return .gauge(row, word: now.lineWord) }
        if now.standing == .waiting { return .spinner }
        return now.sentences.first.map(End.sentence)
    }

    // MARK: - The rows, and what the standing says beside them

    /// A row for each limit. None on a line, and none while there are no numbers.
    var rows: [AccountNow.Row]? { face == .line ? nil : now.reading?.rows }

    /// What the standing says above the rows, where nothing can be done about it: why nothing newer came stands with "As of",
    /// above the numbers it speaks of. Under the last row it would read as that one limit's verdict.
    var aboveRows: String? {
        guard rows != nil, now.step == nil, !now.sentences.isEmpty else { return nil }
        return sentences
    }

    /// What stands under the header, and under the rows where there are any.
    enum Under: Hashable, Sendable {
        /// What the standing says, beside the button for what a person can do about it.
        case button(AccountNow.Step, String)
        /// What the standing says where there is no number to stand above. While the account waits a spinner turns beside it.
        case sentence(String, spins: Bool)
    }

    /// None on a line, which has its button at its end.
    var under: Under? {
        guard face != .line else { return nil }
        if let step = now.step { return .button(step, sentences) }
        return now.reading == nil ? .sentence(sentences, spins: now.standing == .waiting) : nil
    }

    private var sentences: String { now.sentences.joined(separator: " ") }

    // MARK: - An opened card

    /// What an opened card has under all that.
    struct Opened: Sendable {
        /// None when the newest reading holds no limit.
        let week: AccountNow.Week?
        let plan: String?
        let spend: String
    }

    /// Kit says no money of an account that was never read. That account has no plan and no week either, so its card opens to
    /// nothing more.
    var opened: Opened? {
        guard face == .opened, let spend = now.spend else { return nil }
        return Opened(week: now.reading?.week, plan: now.plan, spend: spend)
    }
}

extension CardFace {
    /// What VoiceOver is told that a press does, and where the person finds what else he can do: a line has no menu. It is said
    /// of an account that was never read too, though its card opens to nothing more.
    nonisolated var hint: String {
        switch self {
        case .line: "Opens the account's history. This card's own actions can move it."
        case .rows: "Opens the account's history. The actions menu can move it."
        case .opened: "Closes the account's history. The actions menu can move it."
        }
    }

    /// Whether the name is what is cut first where the header has too little room. On a line it gives way to the note and the
    /// line's end. On the other two faces the plan gives way to it.
    nonisolated var nameGivesWay: Bool { self == .line }
}

extension AccountNow.Note {
    /// Whether the note warns. One that does has the name's ink and a heavier letter, and one that says how old the numbers are
    /// is secondary.
    nonisolated var warns: Bool {
        if case .warning = self { true } else { false }
    }
}
