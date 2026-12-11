import Foundation
import Health
import Kit
import Testing

/// Which lines are the panel's first steps, and the button each one shows, on Macs described by hand.
@Suite("The first steps")
struct FirstStepsTests {
    /// A Mac where everything is set up, in a release build.
    static let allWell = HealthFacts(
        accounts: [AccountFact(id: AccountID("W"), name: "Work", provider: "Anthropic", signedIn: true)], connection: .connected, deckIsOn: true,
        panesAreAllowed: true, paneNames: ["Accessibility"], login: .on, sessions: SessionsFact(count: 1, onUnknownAccount: 0, withoutWeek: 0)
    )

    /// Each first step as its line's id and the name of its button, or nil for a step with no button.
    func steps(_ facts: HealthFacts) -> [[String?]] {
        Health.firstSteps(Health.lines(facts)).map { [$0.id, $0.step?.action?.label] }
    }

    @Test("A first launch has four steps, in order: an account, Claude Code, iTerm2's panes and open at login")
    func firstLaunch() {
        let facts = HealthFacts(
            accounts: [], connection: .notConnected, deckIsOn: true, panesAreAllowed: false, paneNames: ["Accessibility"],
            login: .off, sessions: SessionsFact(count: 0, onUnknownAccount: 0, withoutWeek: 0)
        )
        #expect(steps(facts) == [
            ["accounts", "Add Account…"], ["claudeCode", "Connect Claude Code"],
            ["panes", "Allow…"], ["login", "Turn On"],
        ])
    }

    @Test("A step that is done leaves, and a Mac that is set up has none")
    func doneLeaves() {
        var facts = Self.allWell
        #expect(steps(facts).isEmpty)
        facts.connection = .notConnected
        #expect(steps(facts) == [["claudeCode", "Connect Claude Code"]])
        facts.login = .waitingForApproval
        #expect(steps(facts) == [["claudeCode", "Connect Claude Code"], ["login", "Open Login Items…"]])
    }

    @Test("A broken sign-in, a Deck he turned off and sessions on an account that is not in QotaFolio are not first steps")
    func notFirstSteps() {
        var facts = Self.allWell
        facts.accounts = [AccountFact(id: AccountID("H"), name: "Home", provider: "Anthropic", signedIn: false)]
        facts.deckIsOn = false
        facts.sessions = SessionsFact(count: 2, onUnknownAccount: 1, withoutWeek: 0)
        let lines = Health.lines(facts)
        #expect(lines.filter { $0.state != .ok }.map(\.id) == ["accounts.H", "deck", "sessions"])
        #expect(Health.firstSteps(lines).isEmpty)
    }

    @Test("Updates is not a part a person sets up: switched off or from a disk image, its line is no first step")
    func updatesAreNoFirstStep() {
        var facts = Self.allWell
        for updating in [Updating.off, .readOnly, .failing("x")] {
            facts.updating = updating
            #expect(steps(facts).isEmpty)
            #expect(Health.lines(facts).contains { $0.part == .updates && $0.state != .ok })
        }
    }

    @Test("A development build has no login step, and a step with no button is still a step")
    func developmentAndTaken() {
        var facts = Self.allWell
        facts.login = nil
        facts.connection = .taken
        #expect(steps(facts) == [["claudeCode", nil]])
    }
}
