// One real Deck over one iTerm2 window: the panel, the page in it, and the loops that keep it over its window. Its
// holder gives it the window, the page's folder, a preferences store and the newest cards, and says when it shows.
// It knows nothing of the hub or of Kit's cards: any value that encodes to the page's cards will do.
//
// The rules are DeckWindow's, and the Deck feeds them what it reads and draws what they say: `Follower` says when
// to look at the window, `Place` and `Home` where the Deck sits, `Gesture` what a press does, `DeckLevel` where the
// panel is among the windows, `Push` which cards go to the page and when, and `DeckMemory` what is kept.
import AppKit
import DeckHost
import DeckWindow
import Foundation
import ITerm2

@MainActor
public final class WindowDeck {
    public let window: WindowNumber
    /// The page's host. The holder pushes cards through `offer`; a proof may time the host itself.
    public let host: DeckHost
    /// The panel's frame on the screen, with the origin at the bottom left of the primary screen.
    public var frame: CGRect { panel.frame }
    /// Whether the panel is the key window. It never is: a proof reads it.
    public var isKey: Bool { panel.isKeyWindow }
    /// Called when a look finds the window off the screen's list: minimized, on another Space, or closed. The holder
    /// asks iTerm2's windows which.
    public var windowGone: (@MainActor () -> Void)?

    let panel: Panel
    private let mac: Mac
    private let preferences: UserDefaults
    private var loops: Loops?
    /// The places kept in the preferences, read anew each time, so two Decks never hold two copies of the one place.
    private var memory: DeckMemory { DeckMemory(stored: preferences.data(forKey: DeckMemory.key)) }

    private(set) var follower = Follower()
    private(set) var push = Push<Pushed>()
    private(set) var smallest = Smallest(CGSize(width: 1, height: 1))
    private(set) var look: Look
    private(set) var gesture: Gesture?
    /// Where the panel is now, as the Deck last ordered it.
    private(set) var order = Order.out
    /// The window's frame at the last look, or nil when it is not on screen.
    private var windowFrame: CGRect?
    private var owner: pid_t = 0
    private var wanted = false
    private var loaded = false
    /// Each load of the page, so a push that was in flight when the page ended is not counted against the next.
    private var loads = 0
    /// Whether the page has drawn a push since it was loaded. The panel shows nothing until it has.
    private var drawn = false
    /// Each settle home, so one that was interrupted does not end the drag that interrupted it.
    private var settles = 0
    private var settling = false
    /// When the page's process last ended.
    private var lastEnd: Duration?

    /// The push in flight, the reload of an ended page, and how many pushes have come back. Tests wait on them.
    private(set) var pushing: Task<Void, Never>?
    private(set) var reloading: Task<Void, Never>?
    private(set) var pushed = 0

    /// A Deck over the iTerm2 window `window`, drawing the page in `page`, keeping its place in `preferences`.
    public convenience init(window: WindowNumber, page: URL, preferences: UserDefaults) {
        self.init(window: window, page: page, preferences: preferences, mac: .live)
        loops = Loops(deck: self)
    }

    init(window: WindowNumber, page: URL, preferences: UserDefaults, mac: Mac) {
        self.window = window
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
    }

    /// The holder wants no Deck. Nothing runs while it is hidden.
    public func hide() {
        wanted = false
        follower.deck(shown: false)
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

    // MARK: - Following the window

    /// Whether the Deck needs a display frame: something moves, or cards wait to be pushed to a page on screen.
    var wantsFrames: Bool { follower.rate == .frame || push.wantsFrame }
    var wantsLoops: Bool { wanted }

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
        if windowFrame == nil || !wanted {
            set(.out)
        } else if gesture == nil, !settling {
            let covered = WindowList(records, owner: owner).covers(panel.frame, above: window, primaryHeight: height)
            set(.at(DeckLevel.of(itermIsActive: mac.itermIsActive(), covered: covered, window: window)))
        }
        loops?.update()
    }

    /// The slow timer: a look, and a push if one waits, in case the panel gets no display frames while it is covered.
    func tick() {
        follow()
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

    /// Sets the Deck's frame from its place against the window, unless the owner moves it.
    private func place() {
        guard let windowFrame, gesture == nil, !settling else { return }
        panel.setFrame(whole(placed.frame(in: surroundings(windowFrame))), display: true)
    }

    private var placed: Place {
        memory[.window] ?? Home.place(in: windowFrame ?? .zero)
    }

    private func surroundings(_ window: CGRect) -> Surroundings {
        Surroundings(window: window, screen: mac.visibleFrame(window), smallest: smallest)
    }

    private func set(_ new: Order) {
        guard new != order else { return }
        let wasOut = order == .out
        order = new
        if wasOut, new != .out { panel.alphaValue = drawn ? 1 : 0 }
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

// MARK: - The owner's hand

extension WindowDeck: GripHolder {
    /// How long the Deck takes to settle home when let go near it, and when sent home by a double-click, on a curve
    /// that starts fast and lands softly with no bounce: no force was applied, so nothing overshoots.
    static let settle = (letGo: 0.18, home: 0.2)
    static let curve = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)

    func grab(_ zone: Zone, clicks: Int) {
        stopSettle()
        if clicks >= 2 {
            remember(nil)
            settleHome(over: Self.settle.home)
            return
        }
        follower.ownerDrag(true)
        gesture = Gesture(zone: zone, mouse: mac.mouse(), start: panel.frame)
        loops?.update()
    }

    func drag() {
        guard let gesture else { return }
        panel.setFrame(gesture.frame(mouse: mac.mouse(), smallest: smallest), display: true)
    }

    func letGo() {
        guard let held = gesture else { return }
        gesture = nil
        guard let windowFrame else {
            follower.ownerDrag(false)
            return
        }
        let place = held.place(letGoAt: panel.frame, in: surroundings(windowFrame), current: placed)
        remember(place)
        if place == nil { settleHome(over: Self.settle.letGo) } else { follower.ownerDrag(false) }
        loops?.update()
    }

    func canShrink(from zone: Zone) -> Bool {
        let size = panel.frame.size
        return smallest.allows(CGSize(width: size.width - (zone.xSide == 0 ? 0 : 1), height: size.height - (zone.ySide == 0 ? 0 : 1)))
    }

    /// Keeps the place, or forgets it when the Deck is at home, in the holder's preferences.
    private func remember(_ place: Place?) {
        var memory = self.memory
        memory[.window] = place
        preferences.set(memory.stored, forKey: DeckMemory.key)
    }

    /// Moves the Deck to its home frame, at once under less motion. The follower stands still until it lands.
    private func settleHome(over duration: Double) {
        guard let windowFrame else { return }
        let home = whole(Home.place(in: windowFrame).frame(in: surroundings(windowFrame)))
        if look.lessMotion {
            panel.setFrame(home, display: true)
            follower.ownerDrag(false)
            loops?.update()
            return
        }
        settles += 1
        let settle = settles
        settling = true
        follower.ownerDrag(true)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = Self.curve
            panel.animator().setFrame(home, display: true)
        } completionHandler: { [weak self] in
            Task { @MainActor in self?.settled(settle) }
        }
    }

    private func settled(_ settle: Int) {
        guard settle == settles, settling else { return }
        settling = false
        follower.ownerDrag(false)
        loops?.update()
    }

    /// A press while the Deck settles takes it where it is on the screen: the settle ends at once.
    private func stopSettle() {
        guard settling else { return }
        settles += 1
        settling = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().setFrame(panel.frame, display: false)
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
