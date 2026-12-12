import Foundation
import Kit

/// Everything the Health list reads, as plain values. The app gathers it, and each line is a pure function of its
/// part. `connection` is the reading of the link, as the app makes it, or nil for a build that connects nothing, and
/// `connectFailure` is the system's words for why the last press of Connect made no link.
public nonisolated struct HealthFacts: Equatable, Sendable {
    public var accounts: [AccountFact]
    public var connection: Connection?
    public var connectFailure: String?
    public var deckIsOn: Bool
    public var panesAreAllowed: Bool
    /// Whether this build may ask macOS to read iTerm2's panes at all: `PaneAccess.mayAsk`.
    public var panesMayAsk: Bool
    /// The names of the pane of System Settings where a person allows the app, for this macOS.
    public var paneNames: [String]
    /// Whether QotaFolio updates itself, as the updater says, or nil for a build that has no updater.
    public var updating: Updating?
    /// Nil for an identity that has no login item.
    public var login: LoginFact?
    public var sessions: SessionsFact

    public init(
        accounts: [AccountFact], connection: Connection?, connectFailure: String? = nil, deckIsOn: Bool, panesAreAllowed: Bool,
        panesMayAsk: Bool = true, paneNames: [String], updating: Updating? = nil, login: LoginFact?, sessions: SessionsFact
    ) {
        self.panesMayAsk = panesMayAsk
        self.updating = updating
        (self.accounts, self.connection, self.connectFailure, self.deckIsOn, self.panesAreAllowed, self.paneNames, self.login, self.sessions)
            = (accounts, connection, connectFailure, deckIsOn, panesAreAllowed, paneNames, login, sessions)
    }
}

/// The Health list.
public nonisolated enum Health {
    /// The list a view shows: every line but the app's, in the order of `HealthLine.Part`. The lines for Claude Code,
    /// for updates and for the login item are there only for a build that has them.
    public static func lines(_ facts: HealthFacts) -> [HealthLine] {
        AccountLines.lines(facts.accounts)
            + [ClaudeCodeLine.line(facts.connection, failure: facts.connectFailure)].compactMap { $0 }
            + [DeckLine.line(isOn: facts.deckIsOn), PanesLine.line(isAllowed: facts.panesAreAllowed, mayAsk: facts.panesMayAsk, paneNames: facts.paneNames)]
            + [UpdatesLine.line(facts.updating)].compactMap { $0 }
            + [LoginLine.line(facts.login)].compactMap { $0 }
            + [SessionsLine.line(facts.sessions)]
    }

    /// The parts a person sets up when QotaFolio is new to him, in the list's order. The Deck is on until he turns it
    /// off, so its line is not a step he has yet to take, and the sessions' line asks for an account the accounts'
    /// line already asks for.
    static let setUp: Set<HealthLine.Part> = [.accounts, .claudeCode, .panes, .login]

    /// The first steps, which the panel shows: each line of a part a person sets up that waits for him or is off,
    /// and has a step. A step that is done leaves. An account whose sign-in ended is a repair, which its card shows.
    public static func firstSteps(_ lines: [HealthLine]) -> [HealthLine] {
        lines.filter { setUp.contains($0.part) && ($0.state == .needsYou || $0.state == .off) && $0.step != nil }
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
