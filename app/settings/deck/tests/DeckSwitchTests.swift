import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// The switch on invented defaults, each a file of its own in the test's folder in the temporary folder, so that no
/// test leaves a file in ~/Library/Preferences. The folder goes when the test ends. The processes that live are the
/// ones a test names.
@MainActor
final class DeckSwitchTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "deck-switch-tests-\(UUID().uuidString)", directoryHint: .isDirectory)

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: folder.appending(path: UUID().uuidString).path)!
    }

    private static let one = ProcessStamp(pid: 700, started: 1_796_911_200_000_001)
    private static let two = ProcessStamp(pid: 701, started: 1_796_911_200_000_002)

    /// A switch on a Mac where only these processes live.
    private func deck(_ defaults: UserDefaults, allowedHere: Bool = true, living: [ProcessStamp] = [one, two]) -> DeckSwitch {
        DeckSwitch(defaults: defaults, allowedHere: allowedHere) { pid in living.first { $0.pid == pid } }
    }

    /// The choices as a listener who starts now hears them.
    private func heard(from deck: DeckSwitch) async -> DeckChoices? {
        var changes = deck.changes().makeAsyncIterator()
        return await changes.next()
    }

    @Test("The Deck is on by default until the person turns it off")
    func onByDefault() async {
        let deck = deck(defaults())

        #expect(deck.wanted)
        #expect(deck.isOn)
        #expect(await heard(from: deck) == DeckChoices(byDefault: true))
    }

    @Test("The default is kept, and the next start reads it")
    func theDefaultIsKept() {
        let kept = defaults()
        deck(kept).wanted = false

        #expect(deck(kept).isOn == false)
        #expect(kept.bool(forKey: "settings.deck.showOverITerm2.v1") == false)
    }

    @Test("A listener hears the choices first, and then each change of the default and of a session")
    func aChangeIsHeard() async {
        let deck = deck(defaults())
        var changes = deck.changes().makeAsyncIterator()

        #expect(await changes.next() == DeckChoices(byDefault: true))
        deck.wanted = false
        #expect(deck.isOn == false)
        #expect(await changes.next() == DeckChoices(byDefault: false))
        _ = deck.press(.flip, for: Self.one)
        #expect(await changes.next() == DeckChoices(byDefault: false, against: [Self.one]))
        #expect(deck.isOn == false, "a session's choice leaves the default as it was")
        _ = deck.press(.off, for: Self.one)
        #expect(await changes.next() == DeckChoices(byDefault: false))
    }

    @Test("A press answers with the sentence for that session, and its choice holds through a restart of the app")
    func aPressIsKept() async {
        let kept = defaults()
        #expect(deck(kept).press(.flip, for: Self.one) == "The Deck is off for this session. /deck turns it on.")
        #expect(kept.object(forKey: "settings.deck.showOverITerm2.v1") == nil, "the person chose nothing in Settings")

        let next = deck(kept)
        #expect(next.wanted)
        #expect(await heard(from: next) == DeckChoices(byDefault: true, against: [Self.one]))
        #expect(next.press(.flip, for: Self.one) == "The Deck is on for this session. It shows over iTerm2 while agents work. /deck turns it off.")
        #expect(await heard(from: deck(kept)) == DeckChoices(byDefault: true))
    }

    @Test("Setting the default in Settings sets every session to it, and the next start holds no session's choice")
    func theDefaultClearsTheSessions() async {
        let kept = defaults()
        let first = deck(kept)
        _ = first.press(.off, for: Self.one)
        _ = first.press(.off, for: Self.two)
        first.wanted = false
        #expect(await heard(from: first) == DeckChoices(byDefault: false))
        #expect(await heard(from: deck(kept)) == DeckChoices(byDefault: false))
    }

    /// Process 700 ended and its id was given again: 700 lives, and it is not the one that chose.
    @Test("A press forgets the choice of each process that ended, though another process has its id")
    func endedProcessesAreForgotten() async {
        let kept = defaults()
        _ = deck(kept).press(.off, for: Self.one)
        let later = deck(kept, living: [ProcessStamp(pid: 700, started: 1_796_997_600_000_001), Self.two])
        _ = later.press(.off, for: Self.two)
        #expect(await heard(from: later) == DeckChoices(byDefault: true, against: [Self.two]))
        #expect(kept.stringArray(forKey: "settings.deck.sessions.v1") == ["701 1796911200000002"])
    }

    @Test("A kept line that is not a process's stamp is passed over, and the others are read")
    func aLineThatDoesNotRead() async {
        let kept = defaults()
        kept.set(["", "700", "700 soon", "700 1 2", "701 1796911200000002"], forKey: "settings.deck.sessions.v1")
        #expect(await heard(from: deck(kept)) == DeckChoices(byDefault: true, against: [Self.two]))
    }

    @Test("A lane shows no Deck unless its launch asks, whatever was chosen, and one that asks follows the choice")
    func aLaneIsNoUnlessAsked() {
        let silent = deck(defaults(), allowedHere: false)
        #expect(silent.wanted)
        #expect(silent.isOn == false)

        let asked = deck(defaults(), allowedHere: true)
        #expect(asked.isOn)
        asked.wanted = false
        #expect(asked.isOn == false)
    }
}
