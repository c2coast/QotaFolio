import Foundation
import Kit
import Testing

/// The Health list's text, written once, from lines made by hand.
@Suite("The Health list's text")
struct HealthTextTests {
    @Test("A line is its state, its title and what is true, and a step follows it; the states line up")
    func lines() {
        let lines = [
            HealthLine(part: .accounts, subject: .init(account: AccountID("A"), name: "Work"), title: "Account", says: "Work is signed in.", state: .ok),
            HealthLine(part: .claudeCode, title: "Claude Code", says: "Claude Code is not connected to QotaFolio.", state: .needsYou,
                       step: .init(.connectClaudeCode)),
            HealthLine(part: .accounts, subject: .init(account: AccountID("B"), name: "Home"), title: "Account", says: "Home needs sign-in.", state: .broken),
            HealthLine(part: .deck, title: "The Deck", says: "The Deck is off by default.", state: .off,
                       step: .init(.turnDeckOn)),
        ]
        #expect(HealthLine.text(of: lines) == """
            ok         Account Work: Work is signed in.
            needs you  Claude Code: Claude Code is not connected to QotaFolio.
                       Step: Press Connect Claude Code in QotaFolio's Settings.
            broken     Account Home: Home needs sign-in.
            off        The Deck: The Deck is off by default.
                       Step: Turn on Show the Deck over iTerm2 in QotaFolio's Settings.

            1 step waits for you. 1 part stopped working.

            """)
    }

    @Test("The summary counts steps and broken parts apart, and says when there is nothing to do")
    func summary() {
        func line(_ state: HealthLine.State) -> HealthLine { HealthLine(part: .deck, title: "The Deck", says: "x.", state: state) }
        #expect(HealthLine.text(of: [line(.ok)]).hasSuffix("\nNothing waits for you.\n"))
        #expect(HealthLine.text(of: [line(.needsYou), line(.needsYou), line(.broken), line(.broken)]).hasSuffix("\n2 steps wait for you. 2 parts stopped working.\n"))
        #expect(HealthLine.text(of: [line(.ok), line(.off)]).hasSuffix("\nNothing waits for you.\n"))
        #expect(HealthLine.text(of: [line(.off), line(.broken)]).hasSuffix("\n1 part stopped working.\n"))
        #expect(HealthLine.text(of: []) == "Nothing waits for you.\n")
    }

    @Test("Two accounts of one name are two lines, each named by its account's id, and the words say the name")
    func sameName() {
        let one = HealthLine(part: .accounts, subject: .init(account: AccountID("A"), name: "Work"), title: "Account", says: "Work is signed in.", state: .ok)
        let two = HealthLine(part: .accounts, subject: .init(account: AccountID("B"), name: "Work"), title: "Account", says: "Work is signed in.", state: .ok)
        #expect(one.id == "accounts.A")
        #expect(two.id == "accounts.B")
        #expect(HealthLine.Step.Action.signIn.instruction(subject: two.subject) == "Sign in to Work again from QotaFolio's panel.")
    }
}
