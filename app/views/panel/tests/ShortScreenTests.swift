@testable import QotaFolioKit
import SwiftUI
import Testing

/// The panel on a screen with little room under the menu bar. The slab may be as high as the room, but no higher than 704 points
/// and no lower than 160. Where the row about hidden batteries stands above the list it may have all of the room, and the list
/// keeps to 704. The content asks for no more than that, so the window that is made for that height holds it, footer and all.
///
/// Every number is worked out from the room. The window has 24 points over the slab and 40 under it, for the glass's
/// shadow. The footer is 44 points high. Its `…` is a well of 28 points that ends 10 above the slab's end, so its middle is 24
/// above that end.
@Suite("The panel fits the room that its screen has")
@MainActor struct ShortScreenTests {
    @Test("The slab takes the room it has, up to 704 points, and never less than 160", arguments: [
        (551, 551), (704, 704), (705, 704), (2000, 704), (160, 160), (159, 160), (-40, 160.0),
    ])
    func slab(room: Double, height: Double) {
        let ceiling = SlabCeiling()
        #expect(ceiling.height == 704)
        #expect(ceiling.fit(room: room, underTheRow: false) == height && ceiling.height == height)
    }

    @Test("Where the row about hidden batteries shows, the slab may take all of the room, and never less than 160", arguments: [
        (551, 551), (705, 705), (786, 786), (2000, 2000), (159, 160), (-40, 160.0),
    ])
    func slabUnderTheRow(room: Double, height: Double) {
        let ceiling = SlabCeiling()
        #expect(ceiling.fit(room: room, underTheRow: true) == height && ceiling.height == height)
    }

    /// Under 81 points of row a slab of 786 has 705 left, a point more than the list takes, and one of 740 has 659. A slab of 704
    /// with the row is a panel that was open when the row came.
    @Test("The list has what the row leaves it, up to 704 points", arguments: [
        (704, 0, 704), (551, 0, 551), (2000, 81, 704), (786, 81, 704), (740, 81, 659), (704, 81, 623), (551, 81, 470.0),
    ])
    func list(slab: Double, above: Double, height: Double) {
        #expect(PanelLayout.listHeight(slab: slab, above: above) == height)
    }

    /// In 551 points the slab ends at 24 + 551 = 575, and the middle of the `…` is at 575 - 24 = 551. In 786 the slab has its 704,
    /// and ends at 728.
    @Test("Twenty accounts take the height that the slab may have there and no more, and the footer stands at its end", arguments: [
        (551, 575, 551), (606, 630, 606), (650, 674, 650), (786, 728, 704.0),
    ])
    func twentyAccounts(room: Double, slabEnds: Double, menu: Double) async throws {
        let panel = await HeldPanel(accounts: 20)
        defer { panel.close() }
        panel.show(room: room, window: slabEnds + 40)
        #expect(panel.asks == slabEnds)
        #expect(try panel.footersMenu(isAt: menu))
    }

    /// The slab is the row and a list of 704 points, or the room where that is less. The row is measured alone. It is 81 points on
    /// macOS 27, so 785 fit in 786, and in 740 and 551 the list gives way. The window is as high as the room and the shadow's 64.
    @Test("The row about hidden batteries adds its height to twenty accounts where the screen has it, and the list gives way where not",
          arguments: [551, 740, 786, 2000.0])
    func underTheRow(room: Double) async throws {
        let panel = await HeldPanel(accounts: 20, hiddenBatteries: true)
        defer { panel.close() }
        panel.show(room: room, window: room + 64)
        let slab = min(room, HeldPanel.row + 704)
        #expect(panel.asks == 24 + slab)
        #expect(try #require(panel.list).bounds.height == slab - HeldPanel.row)
        #expect(try panel.footersMenu(isAt: 24 + slab - 24))
    }

    /// The panel's content is made once and kept, so a panel that was shown on a large screen is shown again on a small one.
    @Test("A panel shown again on another screen fits the room there in the same turn")
    func shownAgain() async throws {
        let panel = await HeldPanel(accounts: 20)
        defer { panel.close() }
        for (room, slabEnds) in [(786.0, 728.0), (551, 575), (786, 728), (606, 630)] {
            panel.show(room: room, window: slabEnds + 40)
            #expect(panel.asks == slabEnds)
            #expect(try panel.footersMenu(isAt: slabEnds - 24))
        }
    }

    /// Shown first with room for all of it, the panel says how high the ask for an account and the first steps are together: what
    /// it asks for, less the 24 points over the slab, the row and the footer. In 551 all but the row and the footer scrolls, and
    /// that is less than they need.
    @Test("With no account the ask and the first steps scroll above the footer, which stays", arguments: [false, true])
    func firstLaunch(hiddenBatteries: Bool) async throws {
        let panel = await HeldPanel(accounts: 0, hiddenBatteries: hiddenBatteries, steps: HealthBoardTests.firstLaunch)
        defer { panel.close() }
        let row = hiddenBatteries ? HeldPanel.row : 0
        panel.show(room: 2000, window: 2064)
        let page = panel.asks - 24 - row - 44
        panel.show(room: 551, window: 615)
        #expect(panel.asks == 575)
        #expect(try panel.footersMenu(isAt: 551))
        let list = panel.list
        let shows = Double(try #require(list, "the page does not scroll").bounds.height)
        #expect(shows == 551 - row - 44)
        #expect(page > shows)
    }

    /// The highest question is 247 points and the row above it 81, so both show whole in 551, and at 200 neither does. There the
    /// slab ends at 224. A question ends 20 points above that, with a line of buttons 40 points high, so their middle is at 184.
    @Test("A question asks for no more than the room, under the row about hidden batteries too, and keeps its two buttons")
    func question() async throws {
        let panel = await HeldPanel(accounts: 2, hiddenBatteries: true)
        defer { panel.close() }
        for prompt in [AccountPrompt.rename(panel.accounts.accounts[0].id), .remove(panel.accounts.accounts[0].id)] {
            panel.question.ask(prompt)
            panel.question.answered("The account was not changed.")
            panel.show(room: 551, window: 615)
            #expect(panel.asks < 575)
            panel.show(room: 200, window: 264)
            #expect(panel.asks == 224)
            #expect(panel.buttons.filter { $0 == 184 }.count == 2)
        }
    }
}
