import Foundation
import Testing

/// The switch on invented defaults, each in a domain of its own.
@MainActor
struct DeckSwitchTests {
    private func defaults() -> UserDefaults {
        let suite = "deck-switch-tests-\(UUID().uuidString)"
        let made = UserDefaults(suiteName: suite)!
        made.removePersistentDomain(forName: suite)
        return made
    }

    @Test("The Deck is on until the person turns it off")
    func onByDefault() {
        let deck = DeckSwitch(defaults: defaults())

        #expect(deck.wanted)
        #expect(deck.isOn)
    }

    @Test("A choice is kept in the defaults, and the next start reads it")
    func theChoiceIsKept() {
        let kept = defaults()
        DeckSwitch(defaults: kept).wanted = false

        #expect(DeckSwitch(defaults: kept).isOn == false)
        #expect(kept.bool(forKey: DeckSwitch.key) == false)
    }

    @Test("A change reaches the one place: the answer, and a listener who hears the answer first and then each change")
    func aChangeIsHeard() async {
        let deck = DeckSwitch(defaults: defaults())
        var heard = deck.changes().makeAsyncIterator()

        #expect(await heard.next() == true)
        deck.wanted = false
        #expect(deck.isOn == false)
        #expect(await heard.next() == false)
        deck.wanted = true
        #expect(await heard.next() == true)
    }

    @Test("A lane shows no Deck unless its launch asks, whatever was chosen")
    func aLaneIsNoUnlessAsked() async {
        let silent = DeckSwitch(defaults: defaults(), allowedHere: false)
        #expect(silent.wanted)
        #expect(silent.isOn == false)

        var heard = silent.changes().makeAsyncIterator()
        #expect(await heard.next() == false)

        let asked = DeckSwitch(defaults: defaults(), allowedHere: true)
        #expect(asked.isOn)
    }

    @Test("A lane that asks is held to the choice like any app")
    func aLaneThatAsksFollowsTheChoice() async {
        let asked = DeckSwitch(defaults: defaults(), allowedHere: true)
        var heard = asked.changes().makeAsyncIterator()
        #expect(await heard.next() == true)
        asked.wanted = false
        #expect(await heard.next() == false)
    }
}
