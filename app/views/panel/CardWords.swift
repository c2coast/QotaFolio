import Foundation
import struct Kit.AccountNow
import struct Kit.Provider
import struct Kit.ResetTime
import struct Kit.TimeWords
import QotaFolioCore

/// What one account's card says at a moment: the note its header shows, and the one sentence
/// VoiceOver speaks for it, its label and its value. The card draws and speaks these, and the
/// stage's test reads them, so what a recording proves is what the card says.
///
/// The sentence is informational. A VoiceOver user hears the account the way a sighted user sees
/// it, the name, the plan, then each limit's row in Kit's words, rather than walking a header,
/// three rows and a menu. Nothing in it directs: no "use", no recommendation. The app shows.
public nonisolated struct CardWords: Equatable, Sendable {
    /// The one thing a resting card's header says of its state: a spent account's return, "Back at
    /// Thu 14:52", or the time its last-known numbers were read, "As of Thu 13:13". None otherwise.
    public let note: String?
    /// "Personal, Anthropic": the account's name, or `hiddenAccountName` while names are hidden, then
    /// the provider's name.
    public let label: String
    /// The plan, then each limit's row as Kit says it, then why the newest asking brought no reading
    /// and how old the numbers are: "Max 20x. Weekly, 47% used, resets Fri 13:00, lasts with about
    /// 31% left. Session, 38% used, resets Thu 16:00."
    public let value: String

    /// The words of one card, from the face the card draws, what Kit says of the account at the
    /// moment, `now`, and the words at that moment. The numbers are last known when the live poll
    /// did not land, or when the store's newest asking of the account failed, as after a relaunch.
    /// The reason of a failed asking takes the place of the state's own words.
    public init(account: AccountConfig, face: AccountFace, now: AccountNow?, words: TimeWords, namesHidden: Bool) {
        var backAt: String?
        var asOf: String?
        if face.isSpent {
            if let back = face.returnsAt {
                let day = words.day(ResetTime(back).instant)
                backAt = day
                note = qfLocalized("face.backAt", defaultValue: "Back at \(day)", comment: "Header note on an account with nothing spendable now: the day and time it comes back.")
            } else {
                note = qfLocalized("face.spent", defaultValue: "Spent", comment: "Header note on an account with nothing spendable now and no return time reported.")
            }
        } else if face.isLastKnown || now?.failed != nil, let read = now?.readWords ?? face.observedAt.map(words.day) {
            asOf = read
            note = qfLocalized("face.asOf", defaultValue: "As of \(read)", comment: "Header note when the numbers on the card are the last known ones: the day and time they were read.")
        } else {
            note = nil
        }

        let provider = Provider(account.provider).name
        label = qfLocalized(
            "account.ax.label",
            defaultValue: "\(presentedAccountName(account, namesHidden: namesHidden)), \(provider)",
            comment: "VoiceOver label for an account card: the user's name for the account, then the provider."
        )
        value = Self.clauses(face: face, rows: now?.rows.map(\.spoken) ?? [], backAt: backAt, asOf: asOf,
                             noReading: now?.failed?.sentence).joined(separator: " ")
    }

    private static func clauses(face: AccountFace, rows: [String], backAt: String?, asOf: String?, noReading: String?) -> [String] {
        var clauses: [String] = []
        if let plan = face.planName {
            clauses.append(qfLocalized("face.ax.plan", defaultValue: "\(plan).", comment: "VoiceOver clause naming the account's plan, as the provider spells it."))
        }
        switch face.body {
        case .needsSignIn:
            clauses.append(noReading ?? needsSignIn)
        case .waitingForFirstReading:
            clauses.append(noReading ?? qfLocalized("face.waiting.sentence", defaultValue: "Waiting for the first reading.", comment: "Complete sentence stating that the account is connected and its first reading has not arrived."))
        case .setupIssue:
            clauses.append(noReading ?? setupIssue)
        case .noReading:
            clauses.append(noReading ?? qfLocalized("face.noReading.sentence", defaultValue: "No reading.", comment: "Complete sentence stating that the provider answered with nothing usable and no earlier number exists."))
        case .windows:
            if face.isSpent {
                if let backAt {
                    clauses.append(qfLocalized("face.ax.spentBack", defaultValue: "Spent, back at \(backAt).", comment: "VoiceOver clause for an account with nothing spendable now, and the clock time it comes back."))
                } else {
                    clauses.append(qfLocalized("face.ax.spent", defaultValue: "Spent.", comment: "VoiceOver clause for an account with nothing spendable now and no return time reported."))
                }
            }
            clauses += rows
            if face.needsSignIn {
                clauses.append(noReading ?? needsSignIn)
            } else if face.hasSetupIssue {
                clauses.append(noReading ?? setupIssue)
            } else if let noReading {
                clauses.append(noReading)
            }
            if let asOf {
                clauses.append(qfLocalized("face.ax.asOf", defaultValue: "Numbers as of \(asOf).", comment: "VoiceOver clause saying the numbers on the card are the last known ones, with the clock time they were true at."))
            }
        }
        return clauses
    }

    private static var needsSignIn: String {
        qfLocalized("face.needsSignIn.sentence", defaultValue: "Needs sign-in.", comment: "Complete sentence stating that the account's grant has lapsed and the person signs in again.")
    }

    private static var setupIssue: String {
        qfLocalized("face.setupIssue.sentence", defaultValue: "Setup issue.", comment: "Complete sentence stating that the account cannot be polled until it is repaired.")
    }
}

/// The name a surface shows for an account while names are hidden.
///
/// One rule for the strip's tooltip and sentence, the card and its spoken sentence: while the
/// screen is shared, or while the person has asked for it, an account is called by its provider
/// and nothing else. The person's own name for it is theirs and stays off screen.
public nonisolated func presentedAccountName(_ account: AccountConfig, namesHidden: Bool) -> String {
    namesHidden ? hiddenAccountName(for: account.provider) : account.name
}

/// The provider's name and the word "account": "Anthropic account".
public nonisolated func hiddenAccountName(for provider: AccountProvider) -> String {
    "\(Provider(provider).name) account"
}
