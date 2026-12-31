import Kit
@testable import QotaFolioKit
import SwiftUI
import Testing

/// What the panel's content draws where `panelBody` has said which body is on. The real content is laid out with no window. The
/// window's top is 24 points over the slab, for the glass's shadow, and the footer is 44 points high, with its `…` 24 above its end.
@Suite("What the panel's content draws")
@MainActor struct PanelContentTests {
    /// The app comes to this for one turn of the main loop, after a removal that leaves only hidden accounts, and then shows the
    /// first of them.
    @Test("With every account hidden the panel has no card and keeps its footer, where Settings and Quit are")
    func noVisibleAccount() async throws {
        let panel = await HeldPanel(accounts: 2)
        defer { panel.close() }
        panel.accounts.hidden = Set(panel.accounts.accounts.map(\.id))
        panel.show(room: 704, window: 768)
        #expect(try panel.footersMenu(isAt: panel.asks - 24))
        #expect(panel.list != nil, "A screen of its own stands where the cards, none of them, should.")
        #expect(panel.cardMenus == 0)
    }

    @Test("A list that nobody has read yet is drawn as nothing, and not as an empty one")
    func loading() async {
        let panel = await HeldPanel(accounts: 0)
        defer { panel.close() }
        panel.accounts.loadState = .loading
        panel.show(room: 704, window: 768)
        #expect(panel.asks == 24)
        #expect(panel.list == nil && panel.buttons.isEmpty)
    }

    /// A press would speak through this Mac's VoiceOver, so the list is told to open the card as it is made, and is told nothing
    /// more once it has. The cards are lines, and of the lines only the opened one has a `…`.
    @Test("A card that was open before a question is closed after it", arguments: [AccountPrompt.remove(AccountID("account-0")), .rename(AccountID("account-0"))])
    func anOpenCardAndAQuestion(_ prompt: AccountPrompt) async throws {
        let panel = await HeldPanel(accounts: 3)
        defer { panel.close() }
        let cardMenus = { (_: NSView) in panel.cardMenus }
        panel.density.density = .compact
        panel.accounts.opened = AccountID("account-0")
        panel.show(room: 704, window: 768)
        try #require(try await settled(panel.host, cardMenus, when: { $0 == 1 }) == 1, "No card is open at the start.")
        panel.accounts.opened = nil
        // The list is kept, and its open card with it.
        #expect(try await settled(panel.host, cardMenus, when: { $0 == 1 }) == 1)

        panel.question.ask(prompt)
        #expect(try await settled(panel.host, { _ in panel.list == nil }, when: { $0 }), "The cards are there beside the question.")
        panel.question.clear()
        #expect(try await settled(panel.host, { _ in panel.list != nil }, when: { $0 }), "The cards are not back.")
        #expect(try await settled(panel.host, cardMenus, when: { $0 == 0 }) == 0, "The card is still open.")
    }
}
