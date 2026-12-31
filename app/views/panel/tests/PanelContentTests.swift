@testable import QotaFolioKit
import Testing

/// What the panel's content draws where `panelBody` has said which body is on. The real content is laid out with no window. The
/// window's top is 24 points over the slab, for the glass's shadow, and the footer is 44 points high, with its `…` 24 above its end.
@Suite("What the panel's content draws")
@MainActor struct PanelContentTests {
    /// The slab holds the space round the cards, twice 12, and the footer: 68. The `…` is then at 24 + 68 - 24.
    @Test("With every account hidden the panel has no card and keeps its footer, where Settings and Quit are")
    func noVisibleAccount() async throws {
        let panel = await HeldPanel(accounts: 2)
        defer { panel.close() }
        panel.accounts.hidden = Set(panel.accounts.accounts.map(\.id))
        panel.show(room: 704, window: 768)
        #expect(panel.asks == 24 + 68)
        #expect(try panel.footersMenu(isAt: 68))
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
}
