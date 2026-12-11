import Foundation
import Kit
import Testing

/// The Health list's text, written once, from lines made by hand.
@Suite("The Health list's text")
struct HealthTextTests {
    @Test("A line is its state, its title and what is true, and a step follows it; the states line up")
    func lines() {
        let lines = [
            HealthLine(part: .accounts, subject: "Work", title: "Account", says: "Work is signed in.", state: .ok),
            HealthLine(part: .claudeCode, title: "Claude Code", says: "Claude Code is not connected to QotaFolio.", state: .needsYou,
                       step: .init(words: "Press Connect Claude Code in QotaFolio's Settings.", action: .connectClaudeCode)),
            HealthLine(part: .accounts, subject: "Home", title: "Account", says: "Home needs its sign in.", state: .broken),
            HealthLine(part: .deck, title: "The Deck", says: "The Deck is off.", state: .off,
                       step: .init(words: "Turn on Show the Deck over iTerm2 in QotaFolio's Settings.", action: .turnDeckOn)),
        ]
        #expect(HealthLine.text(of: lines) == """
            ok         Account Work: Work is signed in.
            needs you  Claude Code: Claude Code is not connected to QotaFolio.
                       Step: Press Connect Claude Code in QotaFolio's Settings.
            broken     Account Home: Home needs its sign in.
            off        The Deck: The Deck is off.
                       Step: Turn on Show the Deck over iTerm2 in QotaFolio's Settings.

            1 step waits for you. 1 part stopped working.

            """)
    }

    @Test("The last sentence counts steps and broken parts apart, and says when there is nothing to do")
    func summary() {
        func line(_ state: HealthLine.State) -> HealthLine { HealthLine(part: .deck, title: "The Deck", says: "x.", state: state) }
        #expect(HealthLine.text(of: [line(.ok)]).hasSuffix("\nEverything is set up.\n"))
        #expect(HealthLine.text(of: [line(.needsYou), line(.needsYou), line(.broken), line(.broken)]).hasSuffix("\n2 steps wait for you. 2 parts stopped working.\n"))
        #expect(HealthLine.text(of: [line(.ok), line(.off)]).hasSuffix("\nEverything is set up.\n"))
        #expect(HealthLine.text(of: [line(.off), line(.broken)]).hasSuffix("\n1 part stopped working.\n"))
        #expect(HealthLine.text(of: []) == "Everything is set up.\n")
    }
}
