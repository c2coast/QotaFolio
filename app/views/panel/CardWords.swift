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
    /// "Personal, Anthropic": the account's name, then the provider's name.
    public let label: String
    /// The plan, then each limit's row as Kit says it, then why the newest asking brought no reading
    /// and how old the numbers are: "Max 20x. Weekly, 47% used, resets Fri 13:00, lasts with about
    /// 31% left. Session, 38% used, resets Thu 16:00."
    public let value: String

    /// The words of one card, from the face the card draws, what Kit says of the account at the
    /// moment, `now`, and the words at that moment. The numbers are last known when the live poll
    /// did not land, or when the store's newest asking of the account failed, as after a relaunch.
    /// The reason of a failed asking takes the place of the state's own words.
    public init(account: AccountConfig, face: AccountFace, now: AccountNow?, words: TimeWords) {
        var backAt: String?
        var asOf: String?
        if face.isSpent {
            if let back = face.returnsAt {
                let day = words.day(ResetTime(back).instant)
                backAt = day
                note = "Back at \(day)"
            } else {
                note = "Spent"
            }
        } else if face.isLastKnown || now?.failed != nil, let read = now?.readWords ?? face.observedAt.map(words.day) {
            asOf = read
            note = "As of \(read)"
        } else {
            note = nil
        }

        let provider = Provider(account.provider).name
        label = "\(account.name), \(provider)"
        value = Self.clauses(face: face, rows: now?.rows.map(\.spoken) ?? [], backAt: backAt, asOf: asOf,
                             noReading: now?.failed?.sentence).joined(separator: " ")
    }

    private static func clauses(face: AccountFace, rows: [String], backAt: String?, asOf: String?, noReading: String?) -> [String] {
        var clauses: [String] = []
        if let plan = face.planName {
            clauses.append("\(plan).")
        }
        switch face.body {
        case .needsSignIn:
            clauses.append(noReading ?? needsSignIn)
        case .waitingForFirstReading:
            clauses.append(noReading ?? "Waiting for the first reading.")
        case .setupIssue:
            clauses.append(noReading ?? setupIssue)
        case .noReading:
            clauses.append(noReading ?? "No reading.")
        case .windows:
            if face.isSpent {
                if let backAt {
                    clauses.append("Spent, back at \(backAt).")
                } else {
                    clauses.append("Spent.")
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
                clauses.append("Numbers as of \(asOf).")
            }
        }
        return clauses
    }

    private static var needsSignIn: String {
        "Needs sign-in."
    }

    private static var setupIssue: String {
        "Setup issue."
    }
}
