// One real Deck over one iTerm2 window, or over one pane of it: the panel, the page in it, and the loops that keep
// it there. Its holder gives it the window, the pane when its session's pane is known, the page's folder, a
// preferences store and the newest cards, and says when it shows. It knows nothing of the hub or of Kit's cards: any
// value that encodes to the page's cards will do.
//
// The rules are DeckWindow's, and the Deck feeds them what it reads and draws what they say: `Follower` says when
// to look at the window, `Anchor` and `PaneReading` what the Deck lies on, `Place` and `Home` where it sits on it,
// `Gesture` what a press does, `DeckLevel` where the panel is among the windows, `Push` which cards go to the page
// and when, and `DeckMemory` what is kept. The owner's hand is in `Hand.swift`.
import AppKit
import DeckHost
import DeckWindow
import Foundation
import ITerm2

/// The pane a Deck lies on, with the reader of panes that reads it. The Deck never calls Accessibility itself.
public struct DeckPane: Sendable {
    public let pane: PaneHandle
    public let reader: any PaneSource

    public init(_ pane: PaneHandle, reader: any PaneSource) {
        self.pane = pane
        self.reader = reader
    }
}

@MainActor
public final class WindowDeck {
    public let window: WindowNumber
    /// The pane the Deck lies on, or nil for a Deck over its window.
    public let pane: DeckPane?
    /// The page's host. The holder pushes cards through `offer`; a proof may time the host itself.
    public let host: DeckHost
    /// The panel's frame on the screen, with the origin at the bottom left of the primary screen.
    public var frame: CGRect { panel.frame }
    /// Whether the panel is the key window. It never is: a proof reads it.
    public var isKey: Bool { panel.isKeyWindow }
    /// Whether the Deck ordered its panel in: its window and its pane are on screen and its holder wants it.
    public var isShown: Bool { order != .out }
    /// Called when a look finds the window off the screen's list: minimized, on another Space, or closed. The holder
    /// asks iTerm2's windows which.
    public var windowGone: (@MainActor () -> Void)?
    /// Called when a person presses the Deck's hide button. The Deck has the button only while its holder sets this.
    public var hidePressed: (@MainActor () -> Void)? {
        didSet { panel.grip.canHide = hidePressed != nil }
    }

    let panel: Panel
    let mac: Mac
    let preferences: UserDefaults
    var loops: Loops?
    /// The places kept in the preferences, read anew each time, so two Decks never hold two copies of the one place.
    var memory: DeckMemory { DeckMemory(stored: preferences.data(forKey: DeckMemory.key)) }

    var follower = Follower()
    var gesture: Gesture?
    /// Each settle home, so one that was interrupted does not end the drag that interrupted it.
    var settles = 0
    var settling = false

    private(set) var push = Push<Pushed>()
    private(set) var smallest = Smallest(CGSize(width: 1, height: 1))
    private(set) var look: Look
    /// Where the panel is now, as the Deck last ordered it.
    private(set) var order = Order.out
    /// The window's frame at the last look, or nil when it is not on screen.
    private(set) var windowFrame: CGRect?
    /// The pane as the last read found it, or nil before the first read and while the pane is not on screen.
    private(set) var reading: PaneReading?
    /// The read of the pane in flight. Tests wait on it.
    private(set) var asking: Task<Void, Never>?
    /// Whether a read was asked for while one was in flight, so that one more follows it.
    private var askedAgain = false
    private var owner: pid_t = 0
    private var wanted = false
    private var loaded = false
    /// Each load of the page, so a push that was in flight when the page ended is not counted against the next.
    private var loads = 0
    /// Whether the page has drawn a push since it was loaded. The panel shows nothing until it has.
    private var drawn = false
    /// When the page's process last ended.
    private var lastEnd: Duration?

    /// The push in flight, the reload of an ended page, and how many pushes have come back. Tests wait on them.
    private(set) var pushing: Task<Void, Never>?
    private(set) var reloading: Task<Void, Never>?
    private(set) var pushed = 0

    /// A Deck over the iTerm2 window `window`, or over `pane` in it, drawing the page in `page`, keeping its place in
    /// `preferences`.
    public convenience init(window: WindowNumber, pane: DeckPane? = nil, page: URL, preferences: UserDefaults) {
        self.init(window: window, pane: pane, page: page, preferences: preferences, mac: .live)
        loops = Loops(deck: self)
    }

    init(window: WindowNumber, pane: DeckPane? = nil, page: URL, preferences: UserDefaults, mac: Mac) {
        self.window = window
        self.pane = pane
        self.mac = mac
        self.preferences = preferences
        look = mac.look()
        host = DeckHost(folder: page, size: CGSize(width: 400, height: 180), look: look)
        panel = Panel(page: host.view)
        panel.tint(for: look)
        panel.grip.holder = self
        host.pageEnded = { [weak self] in self?.pageEnded() }
    }

    /// Loads the page. The Deck shows nothing until it has.
    public func load() async throws {
        try await host.load()
        loads += 1
        loaded = true
        loops?.update()
    }

    /// The newest cards: any value that encodes to the cards the page's `show` reads.
    public func offer(_ cards: some Encodable & Sendable) {
        push.offer(Pushed(value: cards))
        loops?.update()
    }

    /// The holder wants the Deck over its window. It shows while the window is on screen, at its place.
    public func show() {
        guard !wanted else { return }
        wanted = true
        follower.deck(shown: true)
        follow()
        readPane()
    }

    /// The holder wants no Deck. Nothing runs while it is hidden, and the pane is read anew when it shows.
    public func hide() {
        wanted = false
        follower.deck(shown: false)
        reading = nil
        set(.out)
        loops?.update()
    }

    /// Hides the Deck and stops everything it runs, for good.
    public func close() {
        hide()
        loops?.stop()
        loops = nil
        panel.close()
    }

    // MARK: - Following the window and the pane

    /// Whether the Deck needs a display frame: something moves, or cards wait to be pushed to a page on screen.
    var wantsFrames: Bool { follower.rate == .frame || push.wantsFrame }
    var wantsLoops: Bool { wanted }

    /// What the Deck lies on now: nothing while its window is not on screen, and, for a Deck over a pane, nothing
    /// until a read finds the pane on screen. A Deck with nothing to lie on is out.
    var anchor: Anchor? {
        guard let windowFrame else { return nil }
        guard pane != nil else { return .window(windowFrame) }
        let height = mac.primaryHeight()
        return reading?.anchor(window: Self.bounds(windowFrame, primaryHeight: height), primaryHeight: height)
    }

    /// The visible frame of the screen the window is on, or nil while it is not on screen.
    var screen: CGRect? { windowFrame.map(mac.visibleFrame) }

    /// Reads the Deck's pane again, off the main actor, while the Deck is wanted and its window is on screen. The Deck
    /// reads at its show and at each slow look, and the holder asks for a read when a post says the focus moved or the
    /// count of agents changed. A read finds the pane, or finds it is not on screen: a
    /// tab that is not selected, or a pane that closed. A read that iTerm2 did not answer changes nothing: the Deck
    /// stays as it is, where it is, and the next look asks again. Nor does a read during which the window moved, since
    /// the pane's bounds and the window's would then be of two moments: the Deck follows the window, and the next look
    /// reads again. A read asked for while one is in flight follows it,
    /// so a change of tab is seen at once. A Deck over its window reads nothing.
    public func readPane() {
        guard let pane, wanted, let windowFrame else { return }
        guard asking == nil else {
            askedAgain = true
            return
        }
        let window = Self.bounds(windowFrame, primaryHeight: mac.primaryHeight())
        asking = Task { [weak self] in
            let found = await Task.detached { pane.reader.read(pane.pane) }.value
            guard let self else { return }
            asking = nil
            let moved = self.windowFrame.map { Self.bounds($0, primaryHeight: mac.primaryHeight()) } != window
            switch found {
            case .found where moved: break
            case let .found(pane): seen(PaneReading(pane: pane, window: window))
            case .gone: seen(nil)
            case .unanswered: break
            }
            if askedAgain {
                askedAgain = false
                readPane()
            }
        }
    }

    private func seen(_ new: PaneReading?) {
        guard wanted, new != reading else { return }
        reading = new
        place()
        arrange(mac.windows())
        loops?.update()
    }

    /// A look at the window, on the slow timer or the display link: where it is, and where the Deck is among the
    /// windows.
    func follow() {
        let records = mac.windows()
        let height = mac.primaryHeight()
        let own = records.first { $0.number == window }
        if let own { owner = own.owner }
        let seen = own.flatMap { $0.isOnScreen ? $0.cocoaFrame(primaryHeight: height) : nil }
        switch follower.read(seen, mouseDown: mac.mouseIsDown(), now: mac.now()) {
        case .none: break
        case .moved(let frame):
            windowFrame = frame
            place()
        case .gone:
            windowFrame = nil
            windowGone?()
        }
        arrange(records)
        loops?.update()
    }

    /// Orders the panel in at its level, or out while it has nothing to lie on or its holder wants no Deck.
    private func arrange(_ records: [WindowRecord]) {
        if anchor == nil || !wanted {
            set(.out)
        } else if gesture == nil, !settling {
            let covered = WindowList(records, owner: owner).covers(panel.frame, above: window, primaryHeight: mac.primaryHeight())
            set(.at(DeckLevel.of(itermIsActive: mac.itermIsActive(), covered: covered, window: window)))
        }
    }

    /// The slow timer: a look, a read of the pane, and a push if one waits, in case the panel gets no display frames
    /// while it is covered.
    func tick() {
        follow()
        readPane()
        pump()
    }

    /// A display frame: a look while something moves, and the next push.
    func displayFrame() {
        if follower.rate == .frame { follow() }
        pump()
    }

    /// A left mouse-down anywhere, at a point on the screen. One on the iTerm2 window may start a drag of it.
    func mouseDown(at point: CGPoint) {
        follower.mouseDown(at: point, now: mac.now())
        loops?.update()
    }

    /// A notice from the system: an app was activated or hid, a Space changed, the screens changed.
    func noticed() {
        follower.notice(now: mac.now())
        follow()
    }

    /// The Mac's appearance or one of its three settings may have changed. The glass and the page take the new look.
    func lookChanged() async {
        let now = mac.look()
        guard now != look else { return }
        look = now
        panel.tint(for: now)
        try? await host.setLook(now)
    }

    /// Sets the Deck's frame from its place against what it lies on, or at home there, unless the owner moves it.
    func place() {
        guard let anchor, let screen, gesture == nil, !settling else { return }
        panel.setFrame(whole(anchor.frame(memory[anchor.reference], screen: screen, smallest: smallest)), display: true)
    }

    /// A frame with its origin at the bottom left, turned into the window list's space, whose origin is at the top left.
    static func bounds(_ frame: CGRect, primaryHeight: Double) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    private func set(_ new: Order) {
        guard new != order else { return }
        let wasOut = order == .out
        order = new
        if wasOut, new != .out { panel.alphaValue = drawn ? 1 : 0 }
        // The pointer may be elsewhere when the Deck comes back, and AppKit says nothing of it meanwhile.
        if new == .out { panel.grip.pointer(isOver: false) }
        mac.order(panel, new, window)
        push.deck(shown: new != .out)
    }

    // MARK: - The push

    /// Pushes the newest cards, if they are due. When the page answers, the Deck takes its smallest sizes.
    private func pump() {
        guard loaded, let cards = push.next() else { return }
        let load = loads
        pushing = Task { [weak self] in
            guard let self else { return }
            let answer = try? await host.show(cards.value, answer: PageAnswer.self)
            guard load == loads else { return }
            push.returned()
            pushed += 1
            if let answer, let first = answer.smallest.first {
                smallest = Smallest(first.size, answer.smallest.dropFirst().map(\.size))
                drawn = true
                place()
                panel.alphaValue = 1
            }
            loops?.update()
        }
    }

    /// The page's process ended. The Deck loads it again and pushes the newest cards. A page that does not load again,
    /// or whose process ends again within ten seconds, as cards that end it each time would, hides the Deck for good,
    /// so no empty glass stays over the terminal and no process starts in a loop.
    private func pageEnded() {
        loaded = false
        let now = mac.now()
        defer { lastEnd = now }
        if let lastEnd, now - lastEnd < .seconds(10) {
            hide()
            return
        }
        reloading = Task { [weak self] in
            guard let self else { return }
            do { try await load() } catch {
                hide()
                return
            }
            push.pageReloaded()
            pump()
        }
    }
}

/// Cards as the holder offered them.
struct Pushed: Sendable {
    let value: any Encodable & Sendable
}

/// What the page's `show` answers: the Deck's smallest sizes for the cards it shows.
struct PageAnswer: Decodable {
    struct Size: Decodable {
        let width: Double
        let height: Double
        var size: CGSize { CGSize(width: width, height: height) }
    }

    let smallest: [Size]
}

/// A frame on whole points, which never shrinks a whole-point smallest size.
func whole(_ frame: CGRect) -> CGRect {
    CGRect(x: frame.minX.rounded(), y: frame.minY.rounded(), width: frame.width.rounded(), height: frame.height.rounded())
}
