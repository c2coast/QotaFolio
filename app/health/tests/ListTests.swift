import Foundation
import Health
import Kit
import Testing

/// The whole list, and the text `qota doctor` prints for it, each against a text written by hand.
@Suite("The Health list")
struct ListTests {
    static let week = ResetTime(Date(timeIntervalSince1970: 1_797_156_000))

    static func account(_ name: String, status: Account.Status = .connected) -> Account {
        Account(id: AccountID(name), provider: .anthropic, name: name, order: 0, status: status, identity: nil)
    }

    static func reading(_ name: String, resets: ResetTime) -> Reading {
        Reading(account: AccountID(name), at: Date(timeIntervalSince1970: 1_796_913_125), limits: [
            Limit(kind: .week, used: Percent(basisPoints: 4000)!, resets: resets),
        ])
    }

    /// A Mac where everything is set up, in a release build.
    static let allWell = HealthFacts(
        accounts: [AccountFact(id: AccountID("W"), name: "Work", provider: "Anthropic", signedIn: true)], connection: .connected, deckIsOn: true,
        panesAreAllowed: true, paneNames: ["Accessibility"], updating: .automatic, login: .on,
        sessions: SessionsFact(count: 1, onUnknownAccount: 0, withoutWeek: 0)
    )

    @Test("The list is in the order of the parts, and a view reads it without the app's line")
    func order() {
        let lines = Health.lines(Self.allWell)
        #expect(lines.map(\.id) == ["accounts.W", "claudeCode", "deck", "panes", "updates", "login", "sessions"])
        #expect(!lines.contains { $0.part == .app })
        #expect(lines.map(\.part.rawValue) == lines.map(\.part.rawValue).sorted { index($0) < index($1) })
    }

    func index(_ part: String) -> Int { HealthLine.Part.allCases.firstIndex { $0.rawValue == part }! }

    @Test("A development build has no line for the login item, and a build with no updater has no line for updates")
    func developmentBuild() {
        var facts = Self.allWell
        facts.login = nil
        #expect(Health.lines(facts).map(\.id) == ["accounts.W", "claudeCode", "deck", "panes", "updates", "sessions"])
        facts.updating = nil
        #expect(Health.lines(facts).map(\.id) == ["accounts.W", "claudeCode", "deck", "panes", "sessions"])
    }

    @Test("A Mac where everything is set up prints every line ok, and says so")
    func textAllWell() {
        #expect(Health.text(Self.allWell, version: "1.12.0") == """
            ok         QotaFolio: QotaFolio 1.12.0 is running.
            ok         Account Work: Work is signed in.
            ok         Claude Code: Claude Code is connected to QotaFolio.
            ok         The Deck: The Deck shows over iTerm2 by default.
            ok         Reading iTerm2's panes: QotaFolio is allowed to read iTerm2's panes, so the Deck sits on the agents' rows.
            ok         Updates: QotaFolio looks for a new version every hour and installs it by itself.
            ok         Open at login: QotaFolio opens when you log in.
            ok         Sessions: Every Claude Code session at work runs on an account QotaFolio can see.

            Nothing waits for you.

            """)
    }

    @Test("A first hour: no account, no Claude Code link, no permission, and no login item; the login item is off, not waiting")
    func textFirstHour() {
        let facts = HealthFacts(
            accounts: [], connection: .notConnected, deckIsOn: true, panesAreAllowed: false,
            paneNames: ["Accessibility"], login: .off, sessions: SessionsFact(count: 0, onUnknownAccount: 0, withoutWeek: 0)
        )
        #expect(Health.text(facts, version: "1.12.0") == """
            ok         QotaFolio: QotaFolio 1.12.0 is running.
            needs you  Accounts: No account is signed in.
                       Step: Open QotaFolio from the menu bar and add an account.
            needs you  Claude Code: Claude Code is not connected to QotaFolio.
                       Step: Press Connect Claude Code in QotaFolio's Settings. After you connect, type /reload-plugins in any Claude Code session that is already open.
            ok         The Deck: The Deck shows over iTerm2 by default.
            needs you  Reading iTerm2's panes: QotaFolio is not allowed to read iTerm2's panes, so the Deck sits over the window, not on the agents' rows.
                       Step: Press Allow… beside Reading iTerm2's panes in QotaFolio's Settings. Turn QotaFolio on in System Settings, under Accessibility. If it is on already, remove it with the minus button, then press Allow… again.
            off        Open at login: QotaFolio does not open when you log in.
                       Step: Turn on Open QotaFolio at login in QotaFolio's Settings.
            ok         Sessions: No Claude Code session is at work.

            3 steps wait for you.

            """)
    }

    @Test("Updates switched off is off and not counted; from a disk image it waits for him; failing, it stopped working")
    func textUpdates() {
        func updatesText(_ updating: Updating) -> [String] {
            var facts = Self.allWell
            facts.updating = updating
            let lines = Health.text(facts, version: "1.12.0").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            let at = lines.firstIndex { $0.contains("Updates:") }!
            let step = lines[at + 1].contains("Step:") ? [lines[at + 1]] : []
            return [lines[at]] + step + [lines.last { !$0.isEmpty }!]
        }
        #expect(updatesText(.off) == [
            "off        Updates: QotaFolio does not update itself.",
            "           Step: Turn on Update QotaFolio automatically in QotaFolio's Settings.",
            "Nothing waits for you.",
        ])
        #expect(updatesText(.readOnly) == [
            "needs you  Updates: QotaFolio is running from a disk image or from its download folder, not from the Applications folder, so it cannot update itself.",
            "           Step: Quit QotaFolio, move it to the Applications folder, and open it from there.",
            "1 step waits for you.",
        ])
        #expect(updatesText(.failing("The update feed did not answer.")) == [
            #"broken     Updates: QotaFolio cannot look for a new version. The updater said: "The update feed did not answer.""#,
            "           Step: If this goes on, download QotaFolio again to get future versions.",
            "1 part stopped working.",
        ])
    }

    @Test("A sign-in that died is broken and counts apart from the steps that wait, and a Deck switched off is not counted at all")
    func textBroken() {
        var facts = Self.allWell
        facts.accounts = [AccountFact(id: AccountID("H"), name: "Home", provider: "Anthropic", signedIn: false, reason: "Refresh token not found or invalid")]
        facts.deckIsOn = false
        #expect(Health.text(facts, version: "1.12.0").split(separator: "\n").suffix(from: 1).prefix(5).joined(separator: "\n") == """
            broken     Account Home: Home needs sign-in. Anthropic would not renew it and said: "Refresh token not found or invalid".
                       Step: Sign in to Home again from QotaFolio's panel.
            ok         Claude Code: Claude Code is connected to QotaFolio.
            off        The Deck: The Deck is off by default.
                       Step: Turn on Show the Deck over iTerm2 in QotaFolio's Settings.
            """)
        #expect(Health.text(facts, version: "1.12.0").hasSuffix("\n1 part stopped working.\n"))
    }

    @Test("When the app is not running, the text is its line alone, with the step")
    func notRunning() {
        #expect(Health.textWhenNotRunning(version: "1.12.0") == """
            needs you  QotaFolio: QotaFolio 1.12.0 is not running.
                       Step: Open QotaFolio from the Applications folder, then run qota doctor again.

            1 step waits for you.

            """)
    }

    // MARK: - The facts of sessions

    static let anthropic = [account("A"), account("B")]

    @Test("A session is on an account QotaFolio cannot see when its week matches no signed-in account, and on no week when its plan has none")
    func sessionsFact() {
        let other = SessionWeek.resets(ResetTime(Date(timeIntervalSince1970: 1_797_156_000 + 86_400)))
        let newest = [Self.reading("A", resets: Self.week), Self.reading("B", resets: Self.week)]
        let fact = SessionsFact(weeks: [.resets(Self.week), other, .noWeek, .unknown], accounts: Self.anthropic, newest: newest)
        #expect(fact == SessionsFact(count: 4, onUnknownAccount: 1, withoutWeek: 1))
    }

    @Test("With no account at all, a session with a week is on an account that QotaFolio cannot see")
    func sessionsNoAccount() {
        #expect(SessionsFact(weeks: [.resets(Self.week)], accounts: [], newest: []) == SessionsFact(count: 1, onUnknownAccount: 1, withoutWeek: 0))
    }
}
