@testable import QotaFolioKit
import SwiftUI
import Testing

/// The keyboard's ring, a test for each thing that a key or the pointer does to it, worked by hand, on a list of four cards. The pointer
/// lies still unless a test moves it.
@Suite("The keyboard's ring")
struct KeyboardRingTests {
    static let still = CGPoint(x: 10, y: 10), elsewhere = CGPoint(x: 10, y: 11)

    /// A ring that an arrow key has shown on the first card.
    static var shown: KeyboardRing {
        var ring = KeyboardRing()
        _ = ring.press(.down, at: 0, of: 4, pointer: still)
        return ring
    }

    @Test("Nothing is drawn until a key is pressed")
    func atFirst() {
        #expect(!KeyboardRing().isShown)
    }

    @Test("The first arrow shows the ring where the focus is and moves nothing", arguments: [KeyboardRing.Arrow.up, .down, .sideways])
    func firstArrow(arrow: KeyboardRing.Arrow) {
        var ring = KeyboardRing()
        let next = ring.press(arrow, at: 1, of: 4, pointer: Self.still)
        #expect(next == nil && ring.isShown)
    }

    /// An arrow pressed on the card at `from`, and where the focus goes. Nil is that it stays.
    struct Move: CustomTestStringConvertible {
        let arrow: KeyboardRing.Arrow
        let from: Int
        let to: Int?
        var testDescription: String { "\(arrow) from \(from)" }
    }

    static let moves = [
        Move(arrow: .down, from: 0, to: 1), Move(arrow: .down, from: 2, to: 3), Move(arrow: .down, from: 3, to: nil),
        Move(arrow: .up, from: 3, to: 2), Move(arrow: .up, from: 1, to: 0), Move(arrow: .up, from: 0, to: nil),
        Move(arrow: .sideways, from: 1, to: nil),
    ]

    @Test("With the ring shown an arrow moves the focus by one card and stays at either end, and one to the side moves nothing", arguments: moves)
    func nextArrow(_ expected: Move) {
        var ring = Self.shown
        let next = ring.press(expected.arrow, at: expected.from, of: 4, pointer: Self.still)
        #expect(next == expected.to && ring.isShown)
    }

    @Test("Return or Space shows the ring, and the card takes the key")
    func takesReturn() {
        var ring = KeyboardRing()
        let taken = ring.pressReturnOrSpace(withControl: false, pointer: Self.still)
        #expect(taken && ring.isShown)
    }

    @Test("With Control the key is macOS's own: the card does not take it, and the ring stays as it was")
    func leavesControlReturn() {
        for before in [KeyboardRing(), Self.shown] {
            var ring = before
            let taken = ring.pressReturnOrSpace(withControl: true, pointer: Self.elsewhere)
            #expect(!taken && ring == before)
        }
    }

    @Test("A card that comes under a pointer lying still leaves the ring")
    func listMovedUnderThePointer() {
        var ring = Self.shown
        ring.pointerEnters(at: Self.still)
        #expect(ring.isShown)
    }

    @Test("A pointer that moved to a card hides the ring, and the next arrow shows it again where the focus is")
    func pointerReturned() {
        var ring = Self.shown
        ring.pointerEnters(at: Self.elsewhere)
        #expect(!ring.isShown)
        let next = ring.press(.down, at: 2, of: 4, pointer: Self.elsewhere)
        #expect(next == nil && ring.isShown)
    }

    /// The pointer lay at one place at the first key and at another at the second. The second counts.
    @Test("It is where the pointer lay at the last key that counts")
    func lastKey() {
        var ring = Self.shown
        _ = ring.pressReturnOrSpace(withControl: false, pointer: Self.elsewhere)
        ring.pointerEnters(at: Self.elsewhere)
        #expect(ring.isShown)
        ring.pointerEnters(at: Self.still)
        #expect(!ring.isShown)
    }

    @Test("An arrow with the ring shown remembers where the pointer lies too")
    func secondArrow() {
        var ring = Self.shown
        _ = ring.press(.down, at: 0, of: 4, pointer: Self.elsewhere)
        ring.pointerEnters(at: Self.elsewhere)
        #expect(ring.isShown)
    }

    /// The list hides the ring as the panel goes, in the reset that `VisitTests` holds.
    @Test("A ring that was hidden is shown again by the first key, where the focus is")
    func hides() {
        var ring = Self.shown
        ring.hide()
        #expect(!ring.isShown)
        let next = ring.press(.down, at: 0, of: 4, pointer: Self.still)
        #expect(next == nil && ring.isShown)
    }
}
