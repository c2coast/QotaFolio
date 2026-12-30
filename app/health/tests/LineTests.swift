import Foundation
import Health
import Kit
import Testing

/// Each line's states, with the sentence written out by hand. The words are plain: complete sentences, and the
/// same name for the same thing every time: "the Deck", "Claude Code", "QotaFolio", "sign-in".
@Suite("The Health list's lines")
struct LineTests {
    /// The line as four values: its state, its sentence, the words beside its step's button, and the button's action.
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

    @Test("An account is signed in, or needs sign-in, with the provider's words when the app kept them, and its line is named by its id")
    func accounts() {
        let said = AccountLines.lines([
            AccountFact(id: AccountID("W"), name: "Work", provider: "Anthropic", signedIn: true),
            AccountFact(id: AccountID("H"), name: "Home", provider: "Anthropic", signedIn: false),
            AccountFact(id: AccountID("L"), name: "Lab", provider: "OpenAI", signedIn: false, reason: "Refresh token not found or invalid"),
            AccountFact(id: AccountID("H2"), name: "Home", provider: "Anthropic", signedIn: true),
        ])
        #expect(said.map(\.id) == ["accounts.W", "accounts.H", "accounts.L", "accounts.H2"])
        #expect(said.map { $0.subject?.name } == ["Work", "Home", "Lab", "Home"])
        #expect(said.map { say($0) } == [
            ["ok", "Work is signed in.", nil, nil],
            ["broken", "Home needs sign-in.", nil, "signIn"],
            ["broken", #"Lab needs sign-in. OpenAI would not renew it and said: "Refresh token not found or invalid"."#,
             nil, "signIn"],
            ["ok", "Home is signed in.", nil, nil],
        ])
        // Words with an end of their own end the sentence, and no period follows the quote.
        let ended = AccountLines.lines([AccountFact(id: AccountID("L"), name: "Lab", provider: "OpenAI", signedIn: false, reason: "The token expired.")])
        #expect(ended.first?.says == #"Lab needs sign-in. OpenAI would not renew it and said: "The token expired.""#)
    }

    @Test("With no account, one line asks for one")
    func noAccount() {
        let said = AccountLines.lines([])
        #expect(said.map(\.id) == ["accounts"])
        #expect(say(said[0]) == [
            "needsYou", "No account is signed in.", nil, "addAccount",
        ])
    }

    @Test("Claude Code: connected, not connected, none on this Mac, at another copy, or something else in the way")
    func claudeCode() {
        #expect(say(ClaudeCodeLine.line(.connected)) == ["ok", "Claude Code is connected to QotaFolio.", nil, nil])
        #expect(say(ClaudeCodeLine.line(.notConnected)) == [
            "needsYou", "Claude Code is not connected to QotaFolio.",
            "After you connect, type /reload-plugins in any Claude Code session that is already open.", "connectClaudeCode",
        ])
        #expect(say(ClaudeCodeLine.line(.noClaudeCode)) == ["ok", "This Mac has no Claude Code, so there is nothing to connect.", nil, nil])
        #expect(say(ClaudeCodeLine.line(.elsewhere("/Applications/QotaFolio.app"))) == [
            "needsYou", "Claude Code is connected to another copy of QotaFolio, at /Applications/QotaFolio.app.",
            nil, "connectClaudeCode",
        ])
        #expect(say(ClaudeCodeLine.line(.taken)) == [
            "needsYou", "Another file is already where QotaFolio connects Claude Code, so QotaFolio does not touch it.",
            "Move ~/.claude/skills/qotafolio out of the way, then press Connect Claude Code in QotaFolio's Settings.", nil,
        ])
        #expect(say(ClaudeCodeLine.line(.readOnly)) == [
            "needsYou", "QotaFolio is running from a disk image or from its download folder, not from the Applications folder, so it cannot connect Claude Code.",
            "Quit QotaFolio, move it to the Applications folder, open it from there, then press Connect Claude Code.", nil,
        ])
    }

    @Test("A press of Connect that made no link is said while the line offers the press, and a build that connects nothing has no line")
    func claudeCodePress() {
        #expect(say(ClaudeCodeLine.line(.notConnected, failure: "Permission denied")) == [
            "needsYou", "QotaFolio could not connect Claude Code: Permission denied.",
            "Check that ~/.claude/skills is a folder you can write in, then press Connect Claude Code again.", "connectClaudeCode",
        ])
        #expect(say(ClaudeCodeLine.line(.elsewhere("/Applications/QotaFolio.app"), failure: "Not a directory")) == [
            "needsYou", "QotaFolio could not connect Claude Code: Not a directory.",
            "Check that ~/.claude/skills is a folder you can write in, then press Connect Claude Code again.", "connectClaudeCode",
        ])
        #expect(say(ClaudeCodeLine.line(.connected, failure: "Permission denied")) == ["ok", "Claude Code is connected to QotaFolio.", nil, nil])
        #expect(ClaudeCodeLine.line(nil) == nil)
    }

    @Test("The Deck is on or off")
    func deck() {
        #expect(say(DeckLine.line(isOn: true)) == ["ok", "The Deck shows over iTerm2 by default.", nil, nil])
        #expect(say(DeckLine.line(isOn: false)) == [
            "off", "The Deck is off by default.", nil, "turnDeckOn",
        ])
    }

    @Test("Reading iTerm2's panes is allowed, or not, and the step covers a switch that is off and an entry that went stale")
    func panes() {
        #expect(say(PanesLine.line(isAllowed: true, paneNames: ["Accessibility"])) == [
            "ok", "QotaFolio is allowed to read iTerm2's panes, so the Deck sits on the agents' rows.", nil, nil,
        ])
        let not = "QotaFolio is not allowed to read iTerm2's panes, so the Deck sits over the window, not on the agents' rows."
        let off = "If it is on already, remove it with the minus button, then press Allow… again."
        #expect(say(PanesLine.line(isAllowed: false, paneNames: ["Accessibility"])) == [
            "needsYou", not, "Turn QotaFolio on in System Settings, under Accessibility. " + off, "allowPanes",
        ])
        #expect(say(PanesLine.line(isAllowed: false, paneNames: ["System & App Protection Override", "Accessibility"])) == [
            "needsYou", not, "Turn QotaFolio on in System Settings, under System & App Protection Override or Accessibility. " + off, "allowPanes",
        ])
        #expect(PanesLine.line(isAllowed: false, paneNames: ["Accessibility"]).title == "Reading iTerm2's panes")
        #expect(HealthLine.Step.Action.allowPanes.label == "Allow…")
        #expect(HealthLine.Step.Action.allowPanes.instruction(subject: nil) == "Press Allow… beside Reading iTerm2's panes in QotaFolio's Settings.")
    }

    @Test("A build that may not ask says so, and offers no step, since no switch in System Settings allows it")
    func panesNeverAsked() {
        #expect(say(PanesLine.line(isAllowed: false, mayAsk: false, paneNames: ["Accessibility"])) == [
            "off",
            "This build is not the signed release, so it never reads iTerm2's panes. The Deck sits over the window, not on the agents' rows.",
            nil, nil,
        ])
    }

    @Test("Updates: by itself, switched off, from a place that cannot update, or failing with the updater's words; a build with no updater has no line")
    func updates() {
        #expect(say(UpdatesLine.line(.automatic)) == [
            "ok", "QotaFolio looks for a new version every hour and installs it by itself.", nil, nil,
        ])
        #expect(say(UpdatesLine.line(.off)) == ["off", "QotaFolio does not update itself.", nil, "updateAutomatically"])
        #expect(say(UpdatesLine.line(.readOnly)) == [
            "needsYou",
            "QotaFolio is running from a disk image or from its download folder, not from the Applications folder, so it cannot update itself.",
            "Quit QotaFolio, move it to the Applications folder, and open it from there.", nil,
        ])
        #expect(say(UpdatesLine.line(.failing("The update feed did not answer."))) == [
            "broken", #"QotaFolio cannot look for a new version. The updater said: "The update feed did not answer.""#,
            "If this goes on, download QotaFolio again to get future versions.", nil,
        ])
        #expect(say(UpdatesLine.line(.failing("The network connection was lost\n"))) == [
            "broken", #"QotaFolio cannot look for a new version. The updater said: "The network connection was lost"."#,
            "If this goes on, download QotaFolio again to get future versions.", nil,
        ])
        #expect(UpdatesLine.line(.failing("Is the server down?"))?.says
            == #"QotaFolio cannot look for a new version. The updater said: "Is the server down?""#)
        #expect(say(UpdatesLine.line(.failing(""))) == [
            "broken", "QotaFolio cannot look for a new version.",
            "If this goes on, download QotaFolio again to get future versions.", nil,
        ])
        #expect(UpdatesLine.line(nil) == nil)
        #expect([Updating.automatic, .off, .readOnly, .failing("x")].allSatisfy { UpdatesLine.line($0)?.part == .updates && UpdatesLine.line($0)?.title == "Updates" })
    }

    @Test("Open at login is on, off or waiting for approval, and an identity with no login item has no line")
    func login() {
        #expect(say(LoginLine.line(.on)) == ["ok", "QotaFolio opens when you log in.", nil, nil])
        #expect(say(LoginLine.line(.off)) == [
            "off", "QotaFolio does not open when you log in.", nil, "openAtLogin",
        ])
        #expect(say(LoginLine.line(.waitingForApproval)) == [
            "needsYou", "macOS is waiting for you to approve QotaFolio in Login Items.",
            "Open System Settings, go to General, then Login Items, and turn QotaFolio on.", "openLoginItemsSettings",
        ])
        #expect(LoginLine.line(nil) == nil)
    }

    @Test("Sessions: none, all seen, on an account QotaFolio cannot see, or on a plan with no week")
    func sessions() {
        let step: String? = nil
        #expect(say(SessionsLine.line(SessionsFact(count: 0, onUnknownAccount: 0, withoutWeek: 0))) == ["ok", "No Claude Code session is at work.", nil, nil])
        #expect(say(SessionsLine.line(SessionsFact(count: 2, onUnknownAccount: 0, withoutWeek: 0))) == [
            "ok", "Every Claude Code session at work runs on an account QotaFolio can see.", nil, nil,
        ])
        #expect(say(SessionsLine.line(SessionsFact(count: 2, onUnknownAccount: 1, withoutWeek: 0))) == [
            "needsYou", "1 Claude Code session is at work on an account that is not in QotaFolio.", step, "addAccount",
        ])
        #expect(say(SessionsLine.line(SessionsFact(count: 3, onUnknownAccount: 2, withoutWeek: 0))) == [
            "needsYou", "2 Claude Code sessions are at work on accounts that are not in QotaFolio.", step, "addAccount",
        ])
        #expect(say(SessionsLine.line(SessionsFact(count: 1, onUnknownAccount: 0, withoutWeek: 1))) == [
            "ok", "1 Claude Code session runs on a plan with no weekly limit, so QotaFolio has no week to show.", nil, nil,
        ])
        #expect(say(SessionsLine.line(SessionsFact(count: 4, onUnknownAccount: 1, withoutWeek: 2))) == [
            "needsYou", "1 Claude Code session is at work on an account that is not in QotaFolio. "
                + "2 Claude Code sessions run on a plan with no weekly limit, so QotaFolio has no week to show.", step, "addAccount",
        ])
    }
}
