import Foundation
@testable import QotaFolioKit
import Testing

/// Whether macOS put the batteries on the menu bar, by the frame of their window. Among the frames are those that were measured: an
/// item that macOS placed, one that it refused, and what the window of an accepted one passes through on its way. The others are
/// made up, to hold one part of the rule at a time.
///
/// A row whose name begins with ODD holds something that is so today and that nobody asked for. The app asks only once the window has
/// held still for a quarter of a second, so the two that an accepted item passes through are not taken for an answer.
@Suite("Whether macOS put the batteries on the menu bar")
struct MenuBarPlacementTests {
    struct Row: CustomTestStringConvertible {
        let testDescription: String
        let frame: CGRect?
        let answer: MenuBarPlacement

        init(_ name: String, _ frame: CGRect?, _ answer: MenuBarPlacement) { (testDescription, self.frame, self.answer) = (name, frame, answer) }
    }

    static func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect { CGRect(x: x, y: y, width: width, height: height) }

    static let rows = [
        Row("there is no window", nil, .pending),
        Row("the window has no height yet", box(0, 0, 130, 0), .pending),
        Row("the window has a height and no width", box(0, 0, 0, 30), .pending),
        Row("on the bar", box(739, 870, 130, 30), .placed),
        Row("on the bar, further to the right", box(1401, 870, 130, 30), .placed),
        Row("on a higher bar", box(739, 870, 130, 33), .placed),
        Row("refused, as it was measured on a Mac", box(0, -17, 130, 22), .hiddenByMenuBarSettings),
        Row("ODD: an accepted item passes through here", box(0, -22, 130, 22), .hiddenByMenuBarSettings),
        Row("ODD: an accepted item passes through here too", box(0, -15, 130, 30), .hiddenByMenuBarSettings),
        Row("refused by its height alone", box(739, 870, 130, 22), .hiddenByMenuBarSettings),
        Row("ODD: refused by its place alone, and a display below the main one has such places", box(739, -400, 130, 30), .hiddenByMenuBarSettings),
    ]

    @Test(arguments: rows) func `the window's frame says it`(row: Row) {
        #expect(menuBarPlacement(ofStatusItemWindowFrame: row.frame) == row.answer)
    }

    @Test("Opened by the key or a second launch, the panel stands in the middle where macOS hides the batteries, and hangs from them where they are placed")
    func whereThePanelOpens() {
        #expect(!MenuBarPlacement.hiddenByMenuBarSettings.panelHangsFromTheBatteries)
        #expect(MenuBarPlacement.placed.panelHangsFromTheBatteries)
    }

    @Test("ODD: before macOS has answered, the panel hangs from the batteries, wherever their window is")
    func whereThePanelOpensBeforeTheAnswer() {
        #expect(MenuBarPlacement.pending.panelHangsFromTheBatteries)
    }
}
