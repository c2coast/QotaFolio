@testable import QotaFolioKit
import SwiftUI
import Testing

/// Where the panel's window stands, each row worked by hand from the rule. The slab is 408 points wide, and at most 704 high where
/// the row about hidden batteries does not show. With the row it may have all of the room. It stands 6 under the batteries' button
/// and centred on it, 8 from the screen's sides and its bottom, and it is never lower than 160. The window has the glass's shadow
/// around it: 24 above, 32 at each side and 40 below. With no button the slab hangs from a rectangle of 1 by 1 at the middle of
/// the visible top.
///
/// A row whose name begins with ODD holds something that is so today and that nobody asked for.
@Suite("Where the panel's window stands")
struct PanelStandTests {
    struct Row: CustomTestStringConvertible {
        let testDescription: String
        let visible: CGRect
        let button: CGRect?
        let rowShows: Bool
        let slab: Double
        let window: CGRect

        init(_ name: String, on visible: CGRect, button: CGRect?, rowShows: Bool = false, slab: Double, window: CGRect) {
            (testDescription, self.visible, self.button, self.rowShows, self.slab, self.window) = (name, visible, button, rowShows, slab, window)
        }
    }

    static func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect { CGRect(x: x, y: y, width: width, height: height) }
    static let usual = box(0, 0, 1440, 870), short = box(0, 70, 1024, 565)

    static let rows = [
        Row("the item as it was measured on a Mac", on: usual, button: box(739, 870, 130, 30), slab: 704, window: box(568, 120, 472, 768)),
        Row("near the right edge", on: usual, button: box(1290, 870, 130, 30), slab: 704, window: box(992, 120, 472, 768)),
        Row("near the left edge", on: usual, button: box(40, 870, 130, 30), slab: 704, window: box(-24, 120, 472, 768)),
        Row("a display to the left of the main one", on: box(-1920, 0, 1920, 1050), button: box(-400, 1050, 130, 30), slab: 704,
            window: box(-571, 300, 472, 768)),
        Row("near the right edge of a display to the left of the main one", on: box(-1920, 0, 1920, 1050), button: box(-150, 1050, 130, 30), slab: 704,
            window: box(-448, 300, 472, 768)),
        Row("no button, on a display to the left of the main one", on: box(-1920, 0, 1920, 1050), button: nil, slab: 704,
            window: box(-1195.5, 300, 472, 768)),
        Row("a short screen with a Dock of 70", on: short, button: box(600, 635, 130, 30), slab: 551, window: box(429, 38, 472, 615)),
        Row("ODD: with less than 160 of room the slab goes below the visible bottom", on: box(0, 500, 1440, 100), button: box(739, 600, 130, 30),
            slab: 160, window: box(568, 394, 472, 224)),
        Row("ODD: with no button the window stands on half a point, from the rectangle's width of 1", on: usual, button: nil, slab: 704,
            window: box(484.5, 120, 472, 768)),
        Row("no button, and the row about hidden batteries", on: usual, button: nil, rowShows: true, slab: 856, window: box(484.5, -32, 472, 920)),
        Row("no button, and the row, on a short screen", on: short, button: nil, rowShows: true, slab: 551, window: box(276.5, 38, 472, 615)),
        Row("ODD: under an item that macOS refused the whole slab is off the screen", on: usual, button: box(0, -17, 130, 22), slab: 160,
            window: box(-24, -223, 472, 224)),
        Row("ODD: under an item whose window has no size yet only clear room is on the screen", on: usual, button: box(0, 0, 130, 0), slab: 160,
            window: box(-24, -206, 472, 224)),
    ]

    @Test("The window stands under the button, or under the middle of the menu bar, and the slab has the room there", arguments: rows)
    func stands(row: Row) {
        let stand = PanelStand(under: row.button, on: row.visible, rowShows: row.rowShows)
        #expect(stand.slabHeight == row.slab)
        #expect(stand.window == row.window)
    }
}
