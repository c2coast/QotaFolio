@testable import DeckWindow
import Testing

@Suite("The push")
struct PushTests {
    @Test("Nothing is due until a value is offered and the Deck shows")
    func nothingToPush() {
        var push = Push<String>()
        #expect(push.next() == nil)
        push.deck(shown: true)
        #expect(push.next() == nil)
    }

    @Test("The caller is asked for frames while a value waits and the Deck shows, through a push in flight, and not after")
    func wantsFrame() {
        var push = Push<String>()
        push.offer("a")
        #expect(!push.wantsFrame)
        push.deck(shown: true)
        #expect(push.wantsFrame)
        #expect(push.next() == "a")
        #expect(!push.wantsFrame)
        push.offer("b")
        #expect(push.wantsFrame)
        #expect(push.next() == nil)
        #expect(push.wantsFrame)
        push.returned()
        #expect(push.next() == "b")
        push.returned()
        #expect(!push.wantsFrame)
        push.offer("c")
        push.deck(shown: false)
        #expect(!push.wantsFrame)
    }

    @Test("Only the newest value is pushed: a value that a newer one replaced before its turn never goes")
    func newestWins() {
        var push = Push<String>()
        push.deck(shown: true)
        push.offer("a")
        push.offer("b")
        push.offer("c")
        #expect(push.next() == "c")
        #expect(push.next() == nil)
    }

    @Test("One push is in flight at a time, and the newest goes when it returns")
    func oneInFlight() {
        var push = Push<String>()
        push.deck(shown: true)
        push.offer("a")
        #expect(push.next() == "a")
        push.offer("b")
        #expect(push.next() == nil)
        push.offer("c")
        #expect(push.next() == nil)
        push.returned()
        #expect(push.next() == "c")
        push.returned()
        #expect(push.next() == nil)
    }

    @Test("Nothing is pushed while the Deck is hidden, and the newest goes first when it shows again")
    func hidden() {
        var push = Push<String>()
        push.deck(shown: true)
        push.offer("a")
        #expect(push.next() == "a")
        push.returned()
        push.deck(shown: false)
        push.offer("b")
        push.offer("c")
        #expect(push.next() == nil)
        push.deck(shown: true)
        #expect(push.next() == "c")
    }

    @Test("When the Deck shows again with nothing new, the newest is pushed again, and once")
    func shownAgainUnchanged() {
        var push = Push<String>()
        push.deck(shown: true)
        push.offer("a")
        #expect(push.next() == "a")
        push.returned()
        push.deck(shown: false)
        push.deck(shown: true)
        #expect(push.next() == "a")
        push.returned()
        #expect(push.next() == nil)
    }

    @Test("A hide while a push is in flight lets it return, and pushes nothing more until the Deck shows")
    func hideDuringPush() {
        var push = Push<String>()
        push.deck(shown: true)
        push.offer("a")
        #expect(push.next() == "a")
        push.deck(shown: false)
        push.offer("b")
        push.returned()
        #expect(push.next() == nil)
        push.deck(shown: true)
        #expect(push.next() == "b")
    }

    @Test("A page that was loaded again is pushed the newest, though a push was in flight")
    func pageReloaded() {
        var push = Push<String>()
        push.deck(shown: true)
        push.offer("a")
        #expect(push.next() == "a")
        push.pageReloaded()
        #expect(push.next() == "a")
    }

    @Test("A value offered while hidden is the one pushed, not an older one that was waiting")
    func hiddenOffer() {
        var push = Push<String>()
        push.offer("a")
        push.deck(shown: true)
        push.deck(shown: false)
        push.offer("b")
        push.deck(shown: true)
        #expect(push.next() == "b")
    }
}
