// A Deck on a pane: it waits for its first read, lies over the rows, leaves with its tab and comes back with it,
// follows a drag of its window between reads, and keeps the owner's place against the pane. The pane is read through
// a reader written by hand. Every expected frame is worked out by hand from World's window and the pane below.
import AppKit
@testable import DeckPanel
import DeckProof
import DeckWindow
import Foundation
import ITerm2
import Testing

/// iTerm2's panes as a test sets them: what each pane reads as, or gone for a pane that is not on screen, and
/// answers to give first, one for each read, in order. While `silent` is set iTerm2 gives no answer at all. It
/// counts its reads.
final class HandPanes: PaneSource, @unchecked Sendable {
    private let lock = NSLock()
    private var panes: [PaneHandle: Pane] = [:]
    private var queue: [PaneAnswer<Pane>] = []
    private var quiet = false
    private var count = 0

    var answers: [PaneAnswer<Pane>] {
        get { lock.withLock { queue } }
        set { lock.withLock { queue = newValue } }
    }

    var silent: Bool {
        get { lock.withLock { quiet } }
        set { lock.withLock { quiet = newValue } }
    }

    subscript(pane: PaneHandle) -> Pane? {
        get { lock.withLock { panes[pane] } }
        set { lock.withLock { panes[pane] = newValue } }
    }

    var reads: Int { lock.withLock { count } }

    func focusedPane(processID: pid_t) -> PaneAnswer<PaneHandle> { .gone }

    func read(_ pane: PaneHandle) -> PaneAnswer<Pane> {
        lock.withLock {
            count += 1
            if quiet { return .unanswered }
            if !queue.isEmpty { return queue.removeFirst() }
            return panes[pane].map { .found($0) } ?? .gone
        }
    }
}

@MainActor
@Suite("A Deck on a pane")
struct PaneDeckTests {
    static let p1 = PaneHandle("p1" as NSString)

    /// Claude Code's foot in a pane of 26 rows: the prompt's lower rule on line 20, the mode line, a blank line, the
    /// main row on 23, and two agent rows. The names end at column 24, after "Look around".
    static let lines = Array(repeating: "", count: 20) + [
        String(repeating: "─", count: 40),
        "  ⏵⏵ accept edits on",
        "",
        "  ⏺ main",
        "  ◯ explore  Look around   12s · ↓ 1.2k tokens",
        "  ◯ plan  Write it down   8s",
    ]

    /// A pane of World's window under a tab bar 70 tall: in the window list its top is at 380 + 70 = 450 and it is 530
    /// tall, to the window's foot at 980. Its grid starts 5 in. A split moves its left edge to `x` and narrows it.
    static func pane(x: Double = 100, width: Double = 1000, top: Double = 450) -> Pane {
        Pane(bounds: CGRect(x: x, y: top, width: width, height: 530), firstCell: CGRect(x: x + 5, y: top, width: 9, height: 20), lines: lines)
    }

    /// Home on the pane, before the page gives a smallest size. A line k's top is at 1080 - 450 - 20k = 630 - 20k
    /// on the screen, so the last row's bottom is 630 - 520 = 110 and the main row's top 630 - 460 = 170: 60 tall. The
    /// right edge is the pane's, 1100, and the left is two cells past the names, 105 + 9 * 26 = 339.
    static let home = CGRect(x: 339, y: 110, width: 761, height: 60)

    static func deck(_ world: World, _ panes: HandPanes) -> WindowDeck {
        WindowDeck(window: World.window, pane: DeckPane(p1, reader: panes), page: Proof.page, preferences: world.preferences, mac: world.mac)
    }

    static func keptOnPane(_ world: World) -> Place? {
        DeckMemory(stored: world.preferences.data(forKey: DeckMemory.key))[.pane]
    }

    @Test("It waits for its first read, lies over the rows, leaves when its tab does and comes back with it")
    func tabLeavesAndReturns() async {
        let world = World(), panes = HandPanes()
        panes[Self.p1] = Self.pane()
        let deck = Self.deck(world, panes)
        deck.show()
        #expect(world.orders.isEmpty, "nothing to lie on before the first read")
        await deck.asking?.value
        #expect(deck.frame == Self.home)
        #expect(world.orders == [.at(.floating)])
        // Another tab is selected: the pane is not in iTerm2's tree.
        panes[Self.p1] = nil
        deck.readPane()
        await deck.asking?.value
        #expect(world.orders == [.at(.floating), .out])
        // The slow look finds it again.
        panes[Self.p1] = Self.pane()
        deck.tick()
        await deck.asking?.value
        #expect(world.orders == [.at(.floating), .out, .at(.floating)])
        #expect(deck.frame == Self.home)
        world.end()
    }

    @Test("A read that iTerm2 does not answer leaves the Deck where it is, and a read that says the pane is gone makes it leave")
    func noAnswerKeeps() async {
        let world = World(), panes = HandPanes()
        panes[Self.p1] = Self.pane()
        let deck = Self.deck(world, panes)
        // No answer to the first read: nothing is known, so the Deck is not out of place, it is not in yet.
        panes.silent = true
        deck.show()
        await deck.asking?.value
        #expect(world.orders.isEmpty)
        panes.silent = false
        deck.tick()
        await deck.asking?.value
        #expect(deck.frame == Self.home)
        #expect(world.orders == [.at(.floating)])
        // iTerm2 is slow for two looks: the Deck keeps its order and its frame, and each look asks again.
        panes.silent = true
        for _ in 0..<2 {
            deck.tick()
            await deck.asking?.value
            #expect(deck.frame == Self.home)
            #expect(deck.isShown)
        }
        #expect(world.orders == [.at(.floating)])
        #expect(panes.reads == 4)
        // It answers that the pane is gone, and the Deck leaves.
        panes.silent = false
        panes[Self.p1] = nil
        deck.tick()
        await deck.asking?.value
        #expect(world.orders == [.at(.floating), .out])
        #expect(!deck.isShown)
        world.end()
    }

    @Test("A read asked for while one is in flight follows it, so a tab that changed during a read is seen at once")
    func readsAgain() async {
        let world = World(), panes = HandPanes()
        // The first read finds the pane, and the tab changes before the second.
        panes.answers = [.found(Self.pane()), .gone]
        let deck = Self.deck(world, panes)
        deck.show()
        deck.readPane()
        // The first read, and then the second, which can be over already when the first is heard of. The two orders say
        // what each of them found.
        await deck.asking?.value
        await deck.asking?.value
        #expect(world.orders == [.at(.floating), .out])
        #expect(panes.reads == 2)
        world.end()
    }

    @Test("During a drag of its window it keeps the pane's place in the window, and the next read gives the pane as it is")
    func followsTheWindow() async {
        let world = World(), panes = HandPanes()
        panes[Self.p1] = Self.pane()
        let deck = Self.deck(world, panes)
        deck.show()
        await deck.asking?.value
        // The window goes 50 right and 50 up, with no read between.
        world.windows = [World.record(CGRect(x: 150, y: 330, width: 1000, height: 600))]
        deck.follow()
        #expect(deck.frame == Self.home.offsetBy(dx: 50, dy: 50))
        #expect(panes.reads == 1)
        // A split leaves the pane the right half of the moved window, 500 wide from 650, its top at 400. Its rows'
        // bottom is 1080 - 400 - 520 = 160, its left 655 + 234 = 889, and its right 1150.
        panes[Self.p1] = Self.pane(x: 650, width: 500, top: 400)
        deck.tick()
        await deck.asking?.value
        #expect(deck.frame == CGRect(x: 889, y: 160, width: 261, height: 60))
        world.end()
    }

    @Test("A read during which the window moved is dropped: the Deck follows the window, and the next read places it")
    func readDuringADrag() async {
        let world = World(), panes = HandPanes()
        panes[Self.p1] = Self.pane()
        let deck = Self.deck(world, panes)
        deck.show()
        await deck.asking?.value
        // A read is asked, and the window goes 50 right and 50 up before its answer lands. The answer holds the pane
        // where it was, which taken with the moved window would put the Deck back at the old home.
        deck.readPane()
        world.windows = [World.record(CGRect(x: 150, y: 330, width: 1000, height: 600))]
        deck.follow()
        await deck.asking?.value
        #expect(deck.frame == Self.home.offsetBy(dx: 50, dy: 50))
        // The next look reads the pane where the window now has it.
        panes[Self.p1] = Self.pane(x: 150, top: 400)
        deck.tick()
        await deck.asking?.value
        #expect(deck.frame == Self.home.offsetBy(dx: 50, dy: 50))
        #expect(panes.reads == 3)
        world.end()
    }

    @Test("A place given on a pane is kept against the pane, stays when the pane changes, and a double-click sends it to the pane's home")
    func placeOnThePane() async {
        let world = World(), panes = HandPanes()
        panes[Self.p1] = Self.pane()
        let deck = Self.deck(world, panes)
        deck.show()
        await deck.asking?.value
        let grip = deck.panel.grip
        world.mouse = CGPoint(x: 500, y: 130)
        grip.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 380, y: 30)))
        world.mouse = CGPoint(x: 300, y: 230)
        grip.mouseDragged(with: mouse(.leftMouseDragged, at: CGPoint(x: 380, y: 30)))
        grip.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 380, y: 30)))
        // The frame is 139,210: its centre 519.5 is 80.5 left of the pane's 600, and its bottom 110 above the pane's 100.
        #expect(Self.keptOnPane(world) == Place(dx: -80.5, dy: 110, width: 761, height: 60))
        #expect(world.kept == nil, "the place against the window is not touched")
        // A split puts a pane at its left: it runs from 300 to 1100, centre 700. The place keeps its offset: 700 - 80.5
        // - 380.5 = 239.
        panes[Self.p1] = Self.pane(x: 300, width: 800)
        deck.tick()
        await deck.asking?.value
        #expect(deck.frame == CGRect(x: 239, y: 210, width: 761, height: 60))
        // Home on the narrower pane: the left is 305 + 234 = 539, the right still 1100.
        grip.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 380, y: 30), clicks: 2))
        grip.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 380, y: 30), clicks: 2))
        #expect(Self.keptOnPane(world) == nil)
        #expect(deck.frame == CGRect(x: 539, y: 110, width: 561, height: 60))
        world.end()
    }

    @Test("Let go near the pane's home, the Deck settles there and keeps no place")
    func snapsToThePane() async {
        let world = World(), panes = HandPanes()
        panes[Self.p1] = Self.pane()
        let deck = Self.deck(world, panes)
        deck.show()
        await deck.asking?.value
        let grip = deck.panel.grip
        world.mouse = CGPoint(x: 500, y: 130)
        grip.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 380, y: 30)))
        world.mouse = CGPoint(x: 510, y: 137)
        grip.mouseDragged(with: mouse(.leftMouseDragged, at: CGPoint(x: 380, y: 30)))
        #expect(deck.frame == Self.home.offsetBy(dx: 10, dy: 7))
        grip.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 380, y: 30)))
        #expect(Self.keptOnPane(world) == nil)
        #expect(deck.frame == Self.home)
        world.end()
    }

    @Test("It reads no pane while its window is off the screen or while it is hidden, and a Deck over its window reads none")
    func readsOnlyWhileShown() async {
        let world = World(), panes = HandPanes()
        panes[Self.p1] = Self.pane()
        let deck = Self.deck(world, panes)
        deck.show()
        await deck.asking?.value
        world.windows = []
        deck.tick()
        #expect(deck.asking == nil)
        deck.hide()
        world.windows = [World.record(CGRect(x: 100, y: 380, width: 1000, height: 600))]
        deck.tick()
        deck.readPane()
        #expect(deck.asking == nil)
        #expect(panes.reads == 1)
        let overWindow = world.deck()
        overWindow.show()
        overWindow.readPane()
        #expect(overWindow.asking == nil)
        #expect(overWindow.frame == PanelTests.home)
        world.end()
    }
}
