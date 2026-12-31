@testable import QotaFolioKit
import SwiftUI
import Testing

/// Which curve each change of the panel has, and what is left of it for someone who has asked for less movement. The numbers are
/// written out by hand. How a motion feels is for a person's eyes, and no test holds it.
@Suite("How the panel moves")
struct PanelMotionTests {
    struct Case: CustomTestStringConvertible {
        let testDescription: String
        let motion: @Sendable (Bool) -> Animation?
        let curve: Animation
    }

    static let cases = [
        Case(testDescription: "a card opens or closes", motion: { PanelMotion.card(reduceMotion: $0) }, curve: .smooth(duration: 0.3)),
        Case(testDescription: "the others part", motion: { PanelMotion.part(reduceMotion: $0) }, curve: .smooth(duration: 0.3)),
        Case(testDescription: "a card is lifted", motion: { PanelMotion.lift(reduceMotion: $0) }, curve: .smooth(duration: 0.25)),
        Case(testDescription: "a card is dropped", motion: { PanelMotion.drop(reduceMotion: $0) }, curve: .smooth(duration: 0.35)),
        Case(testDescription: "a card moves from the menu", motion: { PanelMotion.move(reduceMotion: $0) }, curve: .smooth(duration: 0.3)),
    ]

    @Test("Each change has its curve, and with less movement asked for it is there at once", arguments: cases)
    func moves(_ expected: Case) {
        #expect(expected.motion(false) == expected.curve)
        #expect(expected.motion(true) == nil)
    }

    @Test("A part of a card fades on the card's motion, and on a curve of its own where the card has none")
    func fades() {
        #expect(PanelMotion.ownFade(reduceMotion: false) == nil)
        #expect(PanelMotion.ownFade(reduceMotion: true) == .easeInOut(duration: 0.2))
    }

    /// The part that goes is gone before the one that comes can be read, also with less movement asked for.
    @Test("A part that goes for another leaves faster than the other comes")
    func leaves() {
        #expect(PanelMotion.leave == .easeOut(duration: 0.1))
    }

    @Test("The fill of a limit's bar goes to a new reading slowly, and sooner with less movement asked for")
    func fills() {
        #expect(PanelMotion.fill(reduceMotion: false) == .smooth(duration: 0.6))
        #expect(PanelMotion.fill(reduceMotion: true) == .easeInOut(duration: 0.2))
    }

    @Test("A carried card and a pressed button change their size, and with less movement asked for they do not")
    func sizes() {
        #expect(PanelMotion.liftedScale(isLifted: true, reduceMotion: false) == 1.02)
        #expect(PanelMotion.liftedScale(isLifted: true, reduceMotion: true) == 1)
        #expect(PanelMotion.liftedScale(isLifted: false, reduceMotion: false) == 1)
        #expect(PanelMotion.pressedScale(isPressed: true, reduceMotion: false) == 0.96)
        #expect(PanelMotion.pressedScale(isPressed: true, reduceMotion: true) == 1)
        #expect(PanelMotion.pressedScale(isPressed: false, reduceMotion: false) == 1)
    }

    @Test("A press on a button and the answer to the pointer's coming over one are quick")
    func pressAndHover() {
        #expect(PanelMotion.press == .easeOut(duration: 0.1))
        #expect(PanelMotion.hover == .easeOut(duration: 0.15))
    }
}
