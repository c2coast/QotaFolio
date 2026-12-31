import Health
import Kit
@testable import QotaFolioKit
import SwiftUI
import Testing

/// The panel on a screen with little room under the menu bar: the slab is as high as the room and its content asks for no
/// more, so the window that is made for it never grows past the screen's end, and the footer is in it.
///
/// Every number is worked out from the room. The window has 24 points over the slab and 40 under it, for the glass's
/// shadow. The footer's `…` is a well of 28 points that ends 10 above the slab's end, so its middle is 24 above that end.
@Suite("The panel fits the room that its screen has")
@MainActor struct ShortScreenTests {
    @Test("The slab takes the room it has, up to 704 points, and never less than 160", arguments: [
        (551, 551), (704, 704), (705, 704), (2000, 704), (160, 160), (159, 160), (-40, 160.0),
    ])
    func slab(room: Double, height: Double) {
        #expect(PanelLayout.slabHeight(room: room) == height)
        let ceiling = SlabCeiling()
        #expect(ceiling.height == 704)
        #expect(ceiling.fit(room: room) == height && ceiling.height == height)
    }

    /// In 551 points the slab ends at 24 + 551 = 575, and the middle of the `…` is at 575 - 24 = 551.
    @Test("Twenty accounts fill the room and no more, and the footer stands at its end", arguments: [
        (551, 575, 551), (606, 630, 606), (650, 674, 650), (786, 728, 704.0),
    ], [false, true])
    func twentyAccounts(_ screen: (room: Double, slabEnds: Double, menu: Double), hiddenBatteries: Bool) async throws {
        let panel = await HeldPanel(accounts: 20, hiddenBatteries: hiddenBatteries)
        defer { panel.close() }
        panel.show(room: screen.room, window: screen.slabEnds + 40)
        #expect(panel.asks == screen.slabEnds)
        #expect(try panel.footersMenu(isAt: screen.menu))
    }

    /// The panel's content is made once and kept, so a panel that was shown on a large screen is shown again on a small one.
    @Test("A panel shown again on another screen has that screen's height at once")
    func shownAgain() async throws {
        let panel = await HeldPanel(accounts: 20)
        defer { panel.close() }
        for (room, slabEnds) in [(786.0, 728.0), (551, 575), (786, 728), (606, 630)] {
            panel.show(room: room, window: slabEnds + 40)
            #expect(panel.asks == slabEnds)
            #expect(try panel.footersMenu(isAt: slabEnds - 24))
        }
    }

    /// The steps of a first launch and the ask for an account are higher than 551 points together.
    @Test("With no account the first steps scroll, and the footer stays", arguments: [false, true])
    func firstLaunch(hiddenBatteries: Bool) async throws {
        let panel = await HeldPanel(accounts: 0, hiddenBatteries: hiddenBatteries, steps: HealthFacts(
            accounts: [], connection: .notConnected, deckIsOn: true, panesAreAllowed: false, paneNames: ["Accessibility"], login: .off,
            sessions: SessionsFact(count: 0, onUnknownAccount: 0, withoutWeek: 0)))
        defer { panel.close() }
        panel.show(room: 551, window: 615)
        #expect(panel.asks == 575)
        #expect(try panel.footersMenu(isAt: 551))
    }

    /// The highest question is 247 points and the row above it 81, so both show whole in 551, and at 200 neither does.
    @Test("A question asks for no more than the room, under the row about hidden batteries too")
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
        }
    }
}
