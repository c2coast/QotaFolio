@testable import QotaFolioKit
import Testing

/// The columns of a card's limits on widths made up here. A card's content is 360 points wide, a percent with the word
/// used takes 69, ten points part it from the bar, and a name is parted by six from what follows it.
@Suite("The columns of a card's limits")
struct LimitColumnsTests {
    static func columns(names: [Double], resets: [Double]) -> [Double] {
        let columns = LimitColumns(width: 360, names: names, figure: 69, resets: resets)
        return [columns.name, columns.bar, columns.reset]
    }

    /// 360 - 69 - 10 - 98 is 183 for the name and the bar, and 183 - 64 is 119.
    @Test("Usual names and resets have the usual columns, whatever they are")
    func usual() {
        #expect(Self.columns(names: [45, 41], resets: [94]) == [64, 119, 98])
        #expect(Self.columns(names: [58], resets: []) == [64, 119, 98])
    }

    /// The name's column is 114 + 6 = 120, and the bar 183 - 120 = 63.
    @Test("A long name widens its column, and the bar gives way")
    func longName() {
        #expect(Self.columns(names: [45, 114], resets: [94]) == [120, 63, 98])
    }

    /// 360 - 69 - 10 - 150 leaves 131: a bar of 36, and 95 for a name that wants 200.
    @Test("The bar gives way to its shortest and no further, and then the name does")
    func shortestBar() {
        #expect(Self.columns(names: [200], resets: [150]) == [95, 36, 150])
    }

    /// 206 + 69 + 10 + 36 + 98 = 419.
    @Test("With no width to fit, every name is whole over the shortest bar")
    func noWidth() {
        let columns = LimitColumns(width: nil, names: [200], figure: 69, resets: [94])
        #expect([columns.name, columns.bar, columns.width] == [206, 36, 419])
    }
}
