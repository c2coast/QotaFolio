import Foundation
import Kit

/// Everything the Health list reads, as plain values. The app gathers it, and each line is a pure function of its
/// part. `connection` is the reading of the link, as the app makes it.
public nonisolated struct HealthFacts: Equatable, Sendable {
    public var accounts: [AccountFact]
    public var connection: Connection
    public var deckIsOn: Bool
    public var panesAreAllowed: Bool
    /// The names of the pane of System Settings where a person allows the app, for this macOS.
    public var paneNames: [String]
    /// Nil for an identity that has no login item.
    public var login: LoginFact?
    public var sessions: SessionsFact

    public init(
        accounts: [AccountFact], connection: Connection, deckIsOn: Bool, panesAreAllowed: Bool, paneNames: [String],
        login: LoginFact?, sessions: SessionsFact
    ) {
        (self.accounts, self.connection, self.deckIsOn, self.panesAreAllowed, self.paneNames, self.login, self.sessions)
            = (accounts, connection, deckIsOn, panesAreAllowed, paneNames, login, sessions)
    }
}

/// The Health list.
public nonisolated enum Health {
    /// The list a view shows: every line but the app's, in the order of `HealthLine.Part`. The line for the login item
    /// is there only for an identity that has one.
    public static func lines(_ facts: HealthFacts) -> [HealthLine] {
        AccountLines.lines(facts.accounts)
            + [ClaudeCodeLine.line(facts.connection), DeckLine.line(isOn: facts.deckIsOn),
               PanesLine.line(isAllowed: facts.panesAreAllowed, paneNames: facts.paneNames)]
            + [LoginLine.line(facts.login)].compactMap { $0 }
            + [SessionsLine.line(facts.sessions)]
    }

    /// The text of the whole list, as `qota doctor` prints it: the app's line first, as one that runs.
    public static func text(_ facts: HealthFacts, version: String) -> String {
        HealthLine.text(of: [AppLine.line(version: version, running: true)] + lines(facts))
    }

    /// The text when the app is not running: the app's line alone.
    public static func textWhenNotRunning(version: String) -> String {
        HealthLine.text(of: [AppLine.line(version: version, running: false)])
    }
}
