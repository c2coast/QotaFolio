import Foundation

/// What the account now says as a whole, worked out from its standing and its reading, so that no
/// surface words it: the standing's sentences, the step a person can take, the header's note, a
/// line's row, its word and its note, and what VoiceOver says of the card.
extension AccountNow {
    /// What the standing says, a sentence each, in order. Empty while the account is read.
    public var sentences: [String] {
        switch standing {
        case .read: return []
        case .waiting: return ["Waiting for the first reading."]
        case .noLimit: return ["The newest reading holds no limit."]
        case .failed(let failed): return [failed.sentence]
        case .needsSignIn(nil): return ["Needs sign-in."]
        case .needsSignIn(let failed?):
            switch failed.reason {
            // The asking failed for the lost sign-in, and its sentence says so.
            case .needsSignIn, .signInRefused: return [failed.sentence]
            case .rateLimited, .unavailable, .unreadableAnswer, .signInUnreadable, .keychainUnavailable, .misconfigured:
                return [failed.sentence, "Needs sign-in."]
            }
        }
    }

    /// The one thing a person can do about the standing. None while the app gets there by itself.
    public var step: Step? {
        switch standing {
        case .needsSignIn: .signIn
        case .failed(let failed) where failed.reason == .misconfigured: .openSettings
        case .failed: reading == nil ? .askAgain : nil
        case .read, .waiting, .noLimit: nil
        }
    }

    /// The one thing the card's header says: the warning of when a used-up account is back, "Back at Thu
    /// 14:52", or "Spent" when the provider named no time, else when last-known numbers were read, "As of
    /// Thu 13:13". None otherwise.
    public var note: Note? {
        if let usedUp {
            return .warning(usedUp.back.map { "Back at \(words.day($0.instant))" } ?? "Spent")
        }
        return lastKnown.map { .readAt("As of \($0.words)") }
    }

    /// The one limit a card of one line shows: the spent limit that a used-up account waits for, else the account's
    /// first. None while there are no numbers.
    public var lineRow: Row? {
        reading?.rows.first { $0.limit == usedUp?.limit } ?? reading?.rows.first
    }

    /// Which limit a line's bar is, by the title of that limit's row, "Session". None when it is the week: a line
    /// without a word is the week. VoiceOver hears the same title before the same percent, in `spoken`.
    public var lineWord: String? {
        guard let lineRow, lineRow.limit != .week else { return nil }
        return lineRow.title
    }

    /// The one thing a card of one line says beside its name: the header's note when there is one, else the warning
    /// that the line's limit runs out, and when: "runs out Thu 20:00". A limit that lasts says nothing on a line.
    public var lineNote: Note? {
        if let note { return note }
        guard case .read(let read)? = lineRow?.state else { return nil }
        return read.runsOut.map(Note.warning)
    }

    /// What VoiceOver calls the card: "Personal, Anthropic".
    public var label: String { "\(account.name), \(account.provider.name)" }

    /// What VoiceOver says of the card after its label: the plan, that the account is used up, each
    /// limit's row, what the standing says, and how old last-known numbers are. "Max 20x. Weekly, 47%
    /// used, resets Fri 13:00, lasts with about 31% left. Session, 38% used, resets Thu 16:00."
    public var spoken: String {
        var said = plan.map { ["\($0)."] } ?? []
        if let usedUp {
            said.append(usedUp.back.map { "Spent, back at \(words.day($0.instant))." } ?? "Spent.")
        }
        said += reading?.rows.map(\.spoken) ?? []
        said += sentences
        if let lastKnown { said.append("Numbers as of \(lastKnown.words).") }
        return said.joined(separator: " ")
    }

    /// That the account is used up, while its reset alone brings it back. One that needs a sign-in is not
    /// back before that, so only its rows say what is spent.
    private var usedUp: UsedUp? {
        if case .needsSignIn = standing { nil } else { reading?.usedUp }
    }

    /// The reading while its numbers are the last known: nothing newer comes until the standing changes.
    private var lastKnown: Read? {
        switch standing {
        case .failed, .needsSignIn: reading
        case .read, .waiting, .noLimit: nil
        }
    }
}
