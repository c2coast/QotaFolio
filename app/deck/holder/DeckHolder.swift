// The one holder of the Decks: the one reader of the hub's decks and of the Deck's switch, and the keeper of one Deck
// for each spot that shows one, a session's pane or an iTerm2 window.
//
// At each value of every session's deck it takes the events between the last value and this one, reads the world
// once, and feeds them to `DeckBinding`, which says where each Deck lies and whose cards it shows. When a post says
// that a session's lead's own pane has the focus, the holder reads iTerm2's focused pane off the main actor and feeds
// it to the binding as that session's pane. A teammate's pane with the focus is never read as the lead's. At a
// session's first agent, while its lead has said nothing of its focus, the holder reads iTerm2's focused pane too,
// and gives it to the binding as a guess when its lines hold agent rows: Claude Code hears a pane's focus only when it
// changes, so a session started in a pane and never left would otherwise wait for the focus to move. Then it
// keeps exactly the Decks the binding names: it makes and shows the Deck of a spot that has none, offers each the
// newest cards of its session, and closes the Deck of a spot the binding no longer names. A window that iTerm2 no
// longer has is closed, and the binding forgets it.
//
// A Deck on a pane reads its pane at its own slow look. The holder asks each such Deck for a read when a post says
// the focus moved, which is how a change of tab hides it at once, and when its session's count of agents changes.
//
// The switch says whether each session's Deck may show, by the process that runs the session. While a session's may not,
// the holder still feeds the binding, so the Deck lies where it should when it may again, but it reads no pane for that
// session and holds no Deck for it. The read it left out is made when the Deck may show again: of the focused pane when
// the session's lead last said that its pane has the focus, else the guess, when the binding wants one. With every
// session's Deck off, or with no session at work, it holds no Deck, and so no panel, no loop and no read of a pane.
//
// A press of a Deck's hide button goes to the app as the process that runs the Deck's session, and the holder does
// nothing else: the app turns the switch, and the switch's next value closes the Deck. The hub may know no start of a
// session's process. Then nothing names that session to the switch, and its Deck has no hide button.
import AppKit
import DeckPanel
import DeckWindow
import Foundation
import ITerm2
import Kit
import OSLog
import Panes

/// What the holder asks of one Deck: `WindowDeck` on the Mac, a stand-in in a test.
@MainActor
protocol HeldDeck: AnyObject {
    var windowGone: (@MainActor () -> Void)? { get set }
    /// Nil for a Deck that has no hide button.
    var hidePressed: (@MainActor () -> Void)? { get set }
    func load() async throws
    func offer(_ cards: some Encodable & Sendable)
    func show()
    func hide()
    func close()
    func readPane()
}

extension WindowDeck: HeldDeck {}

@MainActor
public final class DeckHolder {
    /// One held Deck: in its window, showing `session`'s cards, the last of which it was offered.
    struct Held {
        let deck: any HeldDeck
        let window: WindowNumber
        var session: SessionID
        var offered: Cards?
    }

    /// What the holder reads of the Mac, and how it makes a Deck. A test hands one written by hand.
    struct Outside {
        /// Whether iTerm2 is the active app, and its front window, now.
        var world: () -> DeckWindow.World
        /// Every window iTerm2 has now, on screen or not.
        var windows: () -> Set<WindowNumber>
        /// iTerm2's process, or nil when it does not run.
        var iTerm2: () -> pid_t?
        /// The reader of panes.
        var panes: any PaneSource
        /// A Deck over a window, or over a pane of it, not yet loaded or shown.
        var make: (WindowNumber, DeckPane?) -> any HeldDeck
    }

    private(set) var held: [DeckSpot: Held] = [:]
    private(set) var binding = DeckBinding()
    /// The reader of panes that the holder and its Decks ask, counted.
    private let panes: CountedPanes
    /// The switch's newest value. Nil until it has said one, and after `stop`: then no Deck may show.
    private var choices: DeckChoices?
    private var last: [Deck] = []
    private let outside: Outside
    /// Turns off the Deck of the session that this process runs, as `/deck off` typed there does.
    private let hide: @MainActor (ProcessStamp) -> Void
    private let log: Logger
    private var reading: [Task<Void, Never>] = []
    /// The reads of the focused pane, one after another, so that the binding takes them in the order of the posts.
    /// Tests wait on the last.
    private(set) var focusRead: Task<Void, Never>?

    /// The holder of the app: each Deck draws the page in `page` and keeps its place in `preferences`. `hide` takes a
    /// press of a Deck's hide button: it turns the Deck of the session that the process runs off in the switch, whose
    /// next value closes it.
    public convenience init(page: URL, preferences: UserDefaults, subsystem: String, hide: @escaping @MainActor (ProcessStamp) -> Void) {
        self.init(outside: Outside(
            world: {
                DeckWindow.World(itermIsActive: ITerm2Identity.isITerm2(NSWorkspace.shared.frontmostApplication?.bundleIdentifier),
                      front: WindowReader.iTerm2Front()?.number)
            },
            windows: WindowReader.iTerm2Windows,
            iTerm2: WindowReader.iTerm2,
            panes: LivePanes(),
            make: { window, pane in WindowDeck(window: window, pane: pane, page: page, preferences: preferences) }),
            subsystem: subsystem, hide: hide)
    }

    init(outside: Outside, subsystem: String = "DeckHolder", hide: @escaping @MainActor (ProcessStamp) -> Void) {
        self.outside = outside
        self.hide = hide
        panes = CountedPanes(outside.panes)
        log = Logger(subsystem: subsystem, category: "deck")
    }

    /// How many times the holder and its Decks have asked the reader of panes, for the focused pane and for a pane, and
    /// the CPU time the app's threads spent inside those reads, in seconds.
    public var reads: (focused: Int, panes: Int, cpu: Double) { panes.counts }

    /// Reads the hub's decks and the switch until `stop`. Each stream has this one reader.
    public func start(decks: AsyncStream<[Deck]>, choices: AsyncStream<DeckChoices>) {
        guard reading.isEmpty else { return }
        reading = [
            Task { [weak self] in for await value in decks { self?.take(value) } },
            Task { [weak self] in for await next in choices { self?.turn(next) } },
        ]
    }

    /// Stops reading, and closes every Deck. The app calls it at its quit, before the hub stops.
    public func stop() {
        for task in reading { task.cancel() }
        reading = []
        focusRead?.cancel()
        choices = nil
        settle()
    }

    /// The sessions whose Deck may show now, as the switch says.
    private var allowed: Set<SessionID> {
        guard let choices else { return [] }
        return Set(last.lazy.filter { choices.shows($0.process) }.map { SessionID($0.session) })
    }

    /// The newest deck of every session.
    func take(_ next: [Deck]) {
        let events = SessionEvent.between(last, next)
        last = next
        if !events.isEmpty {
            let world = outside.world()
            for event in events { binding.apply(event, in: world) }
            let allowed = allowed
            if world.itermIsActive {
                for case let .leadFocus(session, .focused) in events where allowed.contains(session) { readFocusedPane(for: session) }
                for case let .firstAgent(session) in events where allowed.contains(session) && binding.wantsGuess(session) { guessPane(for: session) }
            }
        }
        // A session ends when its window closes, and iTerm2 may keep a closed window for a while to undo the close.
        if events.contains(where: { if case .ended = $0 { true } else { false } }), !binding.shown.isEmpty {
            binding.keep(windows: outside.windows())
        }
        let counts = held.mapValues { $0.offered?.cards.count }
        settle()
        let focusMoved = events.contains {
            switch $0 {
            case .focus, .leadFocus: true
            default: false
            }
        }
        for (spot, kept) in held {
            guard case .pane = spot, let before = counts[spot], focusMoved || before != kept.offered?.cards.count else { continue }
            kept.deck.readPane()
        }
    }

    /// The switch's newest value. A session whose Deck could not show and now may gets the read of its pane that was
    /// not made meanwhile. A person types `/deck` in a pane whose focus never moves, so no later post would ask for it.
    func turn(_ next: DeckChoices) {
        let before = allowed
        choices = next
        let again = allowed.subtracting(before)
        if !again.isEmpty, outside.world().itermIsActive {
            for deck in last where again.contains(SessionID(deck.session)) {
                let session = SessionID(deck.session)
                if deck.leadFocus == .focused { readFocusedPane(for: session) } else if binding.wantsGuess(session) { guessPane(for: session) }
            }
        }
        settle()
    }

    /// A Deck's window left the screen's list. If iTerm2 no longer has it, it is closed.
    func windowGone(_ window: WindowNumber) {
        binding.keep(windows: outside.windows())
        settle()
    }

    /// Reads iTerm2's focused pane off the main actor, after the reads before it, and gives it to the binding as the
    /// session's pane. The binding takes it only while the session still says that its lead's pane has the focus.
    /// iTerm2 may say that the focus is in no pane, and then the session keeps the pane it had. iTerm2 may give no
    /// answer, and then the session keeps its pane too, and the read is asked again, up to `attempts` times in all,
    /// because the post that asked for it does not come again.
    private func readFocusedPane(for session: SessionID) {
        guard let process = outside.iTerm2() else { return }
        let panes = self.panes, before = focusRead
        focusRead = Task { [weak self] in
            await before?.value
            for _ in 0..<Self.attempts {
                let answer = await Task.detached(operation: { panes.focusedPane(processID: process) }).value
                guard let self, !Task.isCancelled else { return }
                switch answer {
                case let .found(pane):
                    binding.apply(.pane(session, pane), in: outside.world())
                    settle()
                    return
                case .gone:
                    return
                case .unanswered:
                    continue
                }
            }
        }
    }

    /// How many times a read of the focused pane is asked while iTerm2 gives no answer.
    static let attempts = 3

    /// Reads iTerm2's focused pane and its lines off the main actor, after the reads before it, and gives the pane to
    /// the binding as the session's guessed pane when the lines hold agent rows. The post of the first agent may come
    /// before Claude Code draws its rows, so a pane with no rows yet, or no answer, is read again, `guesses` times in
    /// all, `guessPause` apart. A focus in no pane ends the guess. Each read takes about a millisecond.
    private func guessPane(for session: SessionID) {
        guard let process = outside.iTerm2() else { return }
        let panes = self.panes, before = focusRead, pause = Self.guessPause
        focusRead = Task { [weak self] in
            await before?.value
            for attempt in 0..<Self.guesses {
                if attempt > 0 { try? await Task.sleep(for: pause) }
                guard let wanted = self?.binding.wantsGuess(session), wanted, !Task.isCancelled else { return }
                let answer = await Task.detached(operation: {
                    panes.focusedPane(processID: process).flatMap { handle in panes.read(handle).map { (handle, $0) } }
                }).value
                guard let self, !Task.isCancelled else { return }
                switch answer {
                case let .found((handle, pane)) where AgentRows.find(in: pane.lines) != nil:
                    binding.apply(.guessedPane(session, handle), in: outside.world())
                    settle()
                    return
                case .gone:
                    return
                case .found, .unanswered:
                    continue
                }
            }
        }
    }

    /// How many times a guess reads the focused pane, and how long it waits between two reads.
    static let guesses = 4
    static let guessPause = Duration.milliseconds(250)

    /// Keeps exactly the Decks the binding names, each offered its session's newest cards. A Deck whose spot moved to
    /// another window is made again there.
    private func settle() {
        let allowed = allowed
        let shown = binding.shown.filter { allowed.contains($0.value.session) }
        for (spot, gone) in held where shown[spot]?.window != gone.window {
            held[spot] = nil
            gone.deck.close()
        }
        let newest = Dictionary(last.map { (SessionID($0.session), $0) }, uniquingKeysWith: { _, newer in newer })
        for (spot, deck) in shown.sorted(by: { $0.value < $1.value }) {
            guard let now = newest[deck.session] else { continue }
            var kept = held[spot] ?? open(spot, deck)
            kept.session = deck.session
            if let process = now.process {
                kept.deck.hidePressed = { [hide] in hide(process) }
            } else {
                kept.deck.hidePressed = nil
            }
            if kept.offered != now.cards {
                kept.deck.offer(now.cards)
                kept.offered = now.cards
            }
            held[spot] = kept
        }
    }

    /// Makes, loads and shows the Deck of a spot. A page that does not load leaves its Deck hidden, and says why.
    private func open(_ spot: DeckSpot, _ shown: Shown) -> Held {
        var pane: DeckPane?
        if case let .pane(handle) = spot { pane = DeckPane(handle, reader: panes) }
        let deck = outside.make(shown.window, pane)
        deck.windowGone = { [weak self] in self?.windowGone(shown.window) }
        Task { [log] in
            do { try await deck.load() } catch {
                log.error("The Deck's page did not load: \(String(describing: error), privacy: .public)")
                deck.hide()
            }
        }
        deck.show()
        return Held(deck: deck, window: shown.window, session: shown.session, offered: nil)
    }
}

/// A reader of panes that counts what it is asked, and the CPU time its callers' threads spend inside each read, so that
/// a lane's report can say how often the app reads iTerm2 and what the reads cost the app. A read is a synchronous call
/// on the caller's thread, so the thread's CPU clock before and after it holds the read's own work and nothing else.
final class CountedPanes: PaneSource, @unchecked Sendable {
    private let source: any PaneSource
    private let lock = NSLock()
    private var focused = 0, read = 0
    private var nanoseconds: UInt64 = 0

    init(_ source: any PaneSource) {
        self.source = source
    }

    var counts: (focused: Int, panes: Int, cpu: Double) { lock.withLock { (focused, read, Double(nanoseconds) / 1e9) } }

    func focusedPane(processID: pid_t) -> PaneAnswer<PaneHandle> {
        timed(&focused) { source.focusedPane(processID: processID) }
    }

    func read(_ pane: PaneHandle) -> PaneAnswer<Pane> {
        timed(&read) { source.read(pane) }
    }

    private func timed<Value>(_ count: inout Int, _ call: () -> Value) -> Value {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let value = call()
        let spent = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
        lock.withLock {
            count += 1
            nanoseconds += spent
        }
        return value
    }
}
