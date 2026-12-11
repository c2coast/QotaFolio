// The one holder of the Decks: the one reader of the hub's decks and of the Deck's switch, and the keeper of one Deck
// for each iTerm2 window that shows one.
//
// At each value of every session's deck it takes the events between the last value and this one, reads the world
// once, and feeds them to `DeckBinding`, which says which session each window's Deck shows. Then it keeps exactly the
// Decks the binding names: it makes and shows the Deck of a window that has none, offers each the newest cards of its
// session, and closes the Deck of a window the binding no longer names. A window that iTerm2 no longer has is
// closed, and the binding forgets it.
//
// The switch decides whether any Deck is held. While it is off the holder still feeds the binding, so the Decks that
// should show come back when it goes on. With the switch off, or with no session at work, it holds no Deck, and so
// no panel and no loop.
import AppKit
import DeckPanel
import DeckWindow
import Foundation
import ITerm2
import Kit
import OSLog

/// What the holder asks of one Deck: `WindowDeck` on the Mac, a stand-in in a test.
@MainActor
protocol HeldDeck: AnyObject {
    var windowGone: (@MainActor () -> Void)? { get set }
    func load() async throws
    func offer(_ cards: some Encodable & Sendable)
    func show()
    func hide()
    func close()
}

extension WindowDeck: HeldDeck {}

@MainActor
public final class DeckHolder {
    /// One held Deck: its window's, showing `session`'s cards, the last of which it was offered.
    struct Held {
        let deck: any HeldDeck
        var session: SessionID
        var offered: Cards?
    }

    /// What the holder reads of the Mac, and how it makes a Deck. A test hands one written by hand.
    struct Outside {
        /// Whether iTerm2 is the active app, and its front window, now.
        var world: () -> DeckWindow.World
        /// Every window iTerm2 has now, on screen or not.
        var windows: () -> Set<WindowNumber>
        /// A Deck over a window, not yet loaded or shown.
        var make: (WindowNumber) -> any HeldDeck
    }

    private(set) var held: [WindowNumber: Held] = [:]
    private(set) var binding = DeckBinding()
    private(set) var isOn = false
    private var last: [Deck] = []
    private let outside: Outside
    private let log: Logger
    private var reading: [Task<Void, Never>] = []

    /// The holder of the app: each Deck draws the page in `page` and keeps its place in `preferences`.
    public convenience init(page: URL, preferences: UserDefaults, subsystem: String) {
        self.init(outside: Outside(
            world: {
                DeckWindow.World(itermIsActive: ITerm2Identity.isITerm2(NSWorkspace.shared.frontmostApplication?.bundleIdentifier),
                      front: WindowReader.iTerm2Front()?.number)
            },
            windows: WindowReader.iTerm2Windows,
            make: { window in WindowDeck(window: window, page: page, preferences: preferences) }),
            subsystem: subsystem)
    }

    init(outside: Outside, subsystem: String = "DeckHolder") {
        self.outside = outside
        log = Logger(subsystem: subsystem, category: "deck")
    }

    /// Reads the hub's decks and the switch until `stop`. Each stream has this one reader.
    public func start(decks: AsyncStream<[Deck]>, isOn: AsyncStream<Bool>) {
        guard reading.isEmpty else { return }
        reading = [
            Task { [weak self] in for await value in decks { self?.take(value) } },
            Task { [weak self] in for await on in isOn { self?.turn(on) } },
        ]
    }

    /// Stops reading, and closes every Deck. The app calls it at its quit, before the hub stops.
    public func stop() {
        for task in reading { task.cancel() }
        reading = []
        isOn = false
        settle()
    }

    /// The newest deck of every session.
    func take(_ next: [Deck]) {
        let events = SessionEvent.between(last, next)
        last = next
        if !events.isEmpty {
            let world = outside.world()
            for event in events { binding.apply(event, in: world) }
        }
        // A session ends when its window closes, and iTerm2 may keep a closed window for a while to undo the close.
        if events.contains(where: { if case .ended = $0 { true } else { false } }), !binding.shown.isEmpty {
            binding.keep(windows: outside.windows())
        }
        settle()
    }

    /// The switch went on or off.
    func turn(_ on: Bool) {
        guard on != isOn else { return }
        isOn = on
        settle()
    }

    /// A Deck's window left the screen's list. If iTerm2 no longer has it, it is closed.
    func windowGone(_ window: WindowNumber) {
        binding.keep(windows: outside.windows())
        settle()
    }

    /// Keeps exactly the Decks the binding names, each offered its session's newest cards.
    private func settle() {
        let shown = isOn ? binding.shown : [:]
        for (window, gone) in held where shown[window] == nil {
            held[window] = nil
            gone.deck.close()
        }
        let newest = Dictionary(last.map { (SessionID($0.session), $0.cards) }, uniquingKeysWith: { _, newer in newer })
        for (window, session) in shown.sorted(by: { $0.key < $1.key }) {
            guard let cards = newest[session] else { continue }
            var kept = held[window] ?? open(window, session)
            kept.session = session
            if kept.offered != cards {
                kept.deck.offer(cards)
                kept.offered = cards
            }
            held[window] = kept
        }
    }

    /// Makes, loads and shows the Deck of a window. A page that does not load leaves its Deck hidden, and says why.
    private func open(_ window: WindowNumber, _ session: SessionID) -> Held {
        let deck = outside.make(window)
        deck.windowGone = { [weak self] in self?.windowGone(window) }
        Task { [log] in
            do { try await deck.load() } catch {
                log.error("The Deck's page did not load: \(String(describing: error), privacy: .public)")
                deck.hide()
            }
        }
        deck.show()
        return Held(deck: deck, session: session, offered: nil)
    }
}
