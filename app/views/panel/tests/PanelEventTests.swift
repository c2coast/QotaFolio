@testable import QotaFolioKit
import Testing

/// What a click or a key is to the open panel, each row worked by hand. 53 is Escape's place on the keyboard, 0 is the A's and 36
/// is Return's. The monitor tells nothing of a modifier key, so a row holds with any of them down.
@Suite("What a click or a key is to the open panel")
struct PanelEventTests {
    static let escape = PanelEvent.key(code: 53), others = [PanelEvent.key(code: 0), .key(code: 36)]

    @Test("Escape in the panel, or in a window that hangs from it, is the panel's, and no window gets it")
    func escapeInThePanel() {
        #expect(Self.escape.answer(in: .panel) == .init(reachesItsWindow: false, tells: .escape))
    }

    @Test("Escape anywhere else goes to its window, and the panel hears nothing", arguments: [PanelEvent.Place.batteries, .elsewhere])
    func escapeElsewhere(place: PanelEvent.Place) {
        #expect(Self.escape.answer(in: place) == .init(reachesItsWindow: true, tells: nil))
    }

    @Test("Another key in the panel goes to its window, and the panel hears nothing", arguments: others)
    func anotherKeyInThePanel(key: PanelEvent) {
        #expect(key.answer(in: .panel) == .init(reachesItsWindow: true, tells: nil))
    }

    @Test("ODD: another key in another window of QotaFolio, or in none, counts as a click there, which Escape does not", arguments: others)
    func anotherKeyElsewhere(key: PanelEvent) {
        #expect(key.answer(in: .elsewhere) == .init(reachesItsWindow: true, tells: .clickInAnotherWindow))
    }

    @Test("A click in the panel or on the batteries goes to its window, and the panel hears nothing", arguments: [PanelEvent.Place.panel, .batteries])
    func clickHere(place: PanelEvent.Place) {
        #expect(PanelEvent.click.answer(in: place) == .init(reachesItsWindow: true, tells: nil))
    }

    @Test("A click beside the batteries, in another window of QotaFolio or in none goes to its window, and the panel hears of it")
    func clickElsewhere() {
        #expect(PanelEvent.click.answer(in: .elsewhere) == .init(reachesItsWindow: true, tells: .clickInAnotherWindow))
    }

    /// AppKit gives a place in the window only for the mouse's events, so whether a key ever comes here is not known. It is what the
    /// code did before this was a value.
    @Test("Another key that says it is on the batteries' button is none of the panel's, as a click there", arguments: others)
    func anotherKeyOnTheBatteries(key: PanelEvent) {
        #expect(key.answer(in: .batteries) == .init(reachesItsWindow: true, tells: nil))
    }
}
