import Foundation
import Health
import Kit
import Testing

/// Each line's states, with the sentence written out by hand. The words are plain: one complete sentence, and the
/// same name for the same thing every time: "the Deck", "Claude Code", "QotaFolio", "sign in".
@Suite("The Health list's lines")
struct LineTests {
    /// The line as four values: its state, its sentence, its step's words and the step's action.
    func say(_ line: HealthLine?) -> [String?] {
        [line?.state.rawValue, line?.says, line?.step?.words, line?.step?.action?.rawValue]
    }

    @Test("QotaFolio runs, or does not run")
    func app() {
        #expect(say(AppLine.line(version: "1.12.0", running: true)) == ["ok", "QotaFolio 1.12.0 is running.", nil, nil])
        #expect(say(AppLine.line(version: "1.12.0", running: false)) == [
            "needsYou", "QotaFolio 1.12.0 is not running.", "Open QotaFolio from the Applications folder, then run qota doctor again.", nil,
        ])
        #expect(AppLine.line(version: "1.12.0", running: true).part == .app)
    }

    @Test("An account is signed in, or needs its sign in, with the provider's reason when the app kept it")
    func accounts() {
        let said = AccountLines.lines([
            AccountFact(name: "Work", provider: "Anthropic", signedIn: true),
            AccountFact(name: "Home", provider: "Anthropic", signedIn: false),
            AccountFact(name: "Lab", provider: "OpenAI", signedIn: false, reason: "Refresh token not found or invalid"),
        ])
        #expect(said.map(\.id) == ["accounts.Work", "accounts.Home", "accounts.Lab"])
        #expect(said.map { say($0) } == [
            ["ok", "Work is signed in.", nil, nil],
            ["broken", "Home needs its sign in.", "Sign in to Home again from QotaFolio's panel.", "signIn"],
            ["broken", #"Lab needs its sign in, because OpenAI refused to renew it and said "Refresh token not found or invalid"."#,
             "Sign in to Lab again from QotaFolio's panel.", "signIn"],
        ])
    }

    @Test("With no account, one line asks for one")
    func noAccount() {
        let said = AccountLines.lines([])
        #expect(said.map(\.id) == ["accounts"])
        #expect(say(said[0]) == [
            "needsYou", "No account is signed in.", "Open QotaFolio from the menu bar and add an account.", "addAccount",
        ])
    }

    @Test("Claude Code: connected, not connected, none on this Mac, at another copy, or something else in the way")
    func claudeCode() {
        #expect(say(ClaudeCodeLine.line(.connected)) == ["ok", "Claude Code is connected to QotaFolio.", nil, nil])
        #expect(say(ClaudeCodeLine.line(.notConnected)) == [
            "needsYou", "Claude Code is not connected to QotaFolio.",
            "Press Connect Claude Code in QotaFolio's Settings. A Claude Code session that is open then needs /reload-plugins.", "connectClaudeCode",
        ])
        #expect(say(ClaudeCodeLine.line(.noClaudeCode)) == ["ok", "This Mac has no Claude Code, so there is nothing to connect.", nil, nil])
        #expect(say(ClaudeCodeLine.line(.elsewhere("/Applications/QotaFolio.app"))) == [
            "needsYou", "Claude Code is connected to another copy of QotaFolio, at /Applications/QotaFolio.app.",
            "Press Connect Claude Code in QotaFolio's Settings to connect it to this copy.", "connectClaudeCode",
        ])
        #expect(say(ClaudeCodeLine.line(.taken)) == [
            "needsYou", "Something that is not QotaFolio's is where QotaFolio connects Claude Code, so QotaFolio leaves it alone.",
            "Move ~/.claude/skills/qotafolio out of the way, then press Connect Claude Code in QotaFolio's Settings.", nil,
        ])
    }

    @Test("The Deck is on or off")
    func deck() {
        #expect(say(DeckLine.line(isOn: true)) == ["ok", "The Deck shows over iTerm2.", nil, nil])
        #expect(say(DeckLine.line(isOn: false)) == [
            "needsYou", "The Deck is off.", "Turn on Show the Deck over iTerm2 in QotaFolio's Settings.", "turnDeckOn",
        ])
    }

    @Test("Reading iTerm2's panes is allowed, or not, and the step covers a switch that is off and an entry that went stale")
    func panes() {
        #expect(say(PanesLine.line(isAllowed: true, paneNames: ["Accessibility"])) == [
            "ok", "QotaFolio may read iTerm2's panes, so the Deck lies on the agents' rows.", nil, nil,
        ])
        let not = "QotaFolio may not read iTerm2's panes, so the Deck lies over the window and not on the agents' rows."
        let off = "If it is on already, select it, remove it with the minus button, and allow it again."
        #expect(say(PanesLine.line(isAllowed: false, paneNames: ["Accessibility"])) == [
            "needsYou", not, "Open System Settings and turn QotaFolio on under Accessibility. " + off, "openAccessSettings",
        ])
        #expect(say(PanesLine.line(isAllowed: false, paneNames: ["System & App Protection Override", "Accessibility"])) == [
            "needsYou", not, "Open System Settings and turn QotaFolio on under System & App Protection Override or Accessibility. " + off, "openAccessSettings",
        ])
    }

    @Test("Open at login is on, off or waiting for approval, and an identity with no login item has no line")
    func login() {
        #expect(say(LoginLine.line(.on)) == ["ok", "QotaFolio opens when you log in.", nil, nil])
        #expect(say(LoginLine.line(.off)) == [
            "needsYou", "QotaFolio does not open when you log in.", "Turn on Open QotaFolio at login in QotaFolio's Settings.", "openAtLogin",
        ])
        #expect(say(LoginLine.line(.waitingForApproval)) == [
            "needsYou", "macOS is waiting for you to approve QotaFolio in Login Items.",
            "Open System Settings, go to Login Items, and turn QotaFolio on.", "openLoginItemsSettings",
        ])
        #expect(LoginLine.line(nil) == nil)
    }

    @Test("Sessions: none, all seen, on an account QotaFolio cannot see, or on a plan with no week")
    func sessions() {
        let step = "Add that account in QotaFolio, and its use shows here."
        #expect(say(SessionsLine.line(SessionsFact(count: 0, onUnknownAccount: 0, withoutWeek: 0))) == ["ok", "No Claude Code session is at work.", nil, nil])
        #expect(say(SessionsLine.line(SessionsFact(count: 2, onUnknownAccount: 0, withoutWeek: 0))) == [
            "ok", "Every Claude Code session at work runs on an account QotaFolio can see.", nil, nil,
        ])
        #expect(say(SessionsLine.line(SessionsFact(count: 2, onUnknownAccount: 1, withoutWeek: 0))) == [
            "needsYou", "1 Claude Code session is at work on an account that QotaFolio cannot see.", step, "addAccount",
        ])
        #expect(say(SessionsLine.line(SessionsFact(count: 3, onUnknownAccount: 2, withoutWeek: 0))) == [
            "needsYou", "2 Claude Code sessions are at work on accounts that QotaFolio cannot see.", step, "addAccount",
        ])
        #expect(say(SessionsLine.line(SessionsFact(count: 1, onUnknownAccount: 0, withoutWeek: 1))) == [
            "ok", "1 Claude Code session runs on a plan with no weekly limit, so QotaFolio has no week to show.", nil, nil,
        ])
        #expect(say(SessionsLine.line(SessionsFact(count: 4, onUnknownAccount: 1, withoutWeek: 2))) == [
            "needsYou", "1 Claude Code session is at work on an account that QotaFolio cannot see. "
                + "2 Claude Code sessions run on a plan with no weekly limit, so QotaFolio has no week to show.", step, "addAccount",
        ])
    }
}
