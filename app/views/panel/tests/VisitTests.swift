@testable import QotaFolioKit
import SwiftUI
import Testing

/// What the panel's list keeps from one visit of the panel to the next.
///
/// When the panel goes away, `AccountListView` hides the keyboard's ring, takes the focus off the cards and puts down a card that is
/// being carried, all in one closure on the change of the store's `isPanelVisible`. The closure hangs on the content of `PanelClock`,
/// and at that same change the panel's root says that the surface has left the screen, so `PanelClock` puts other content in its
/// place. SwiftUI promises nothing of a change that comes as its view leaves. This holds that the closure runs all the same.
///
/// The card in the air shows it. Without a window no key and no pointer reaches the list, so the list is given the card, and the ring
/// and the focus are not looked at. The list is the app's own, in the panel's own root, laid out with no window.
@Suite("What the list keeps between two visits of the panel")
@MainActor struct VisitTests {
    /// Each card is 65 points high with 8 to the next, so its place is 73 from the next one's. The first is carried 100 points down, to
    /// the gap after the second, so the second steps up into the first one's place and the others stay. The carried card is drawn a
    /// little larger from its middle, which moves its `…` by a point.
    @Test("A card that was being carried as the panel closed is back in its place at the next visit")
    func aCarriedCard() async throws {
        let folder = Scratch.place("visit")
        defer { try? FileManager.default.removeItem(at: folder) }
        let accounts = HeldAccounts(4), density = CardDensityChoice(defaults: UserDefaults(suiteName: folder.appending(path: "preferences").path)!)
        accounts.isPanelVisible = true
        let lift = AccountListView.Lift(id: accounts.accounts[0].id, index: 0, translation: 100, gap: 2)
        let host = NSHostingView(rootView: PanelRoot(catalog: accounts, store: accounts, addFlow: accounts, accountPrompt: AccountPromptState(), cardDensity: density,
                                                     ceiling: SlabCeiling(), openSettings: {}, quit: {}) { catalog, store, addFlow in
            AccountListView(catalog: catalog, store: store, visibility: accounts,
                            presses: AccountPresses(list: catalog, signIns: addFlow, visibility: accounts), lift: lift)
        })
        host.frame = CGRect(x: 0, y: 0, width: 472, height: 768)

        try await Self.settles(host)
        let first = Self.menus(host)
        try #require(first.count == 4)
        #expect(Self.near(first[0] - first[1], 100) && Self.near(first[2] - first[1], 146) && Self.near(first[3] - first[2], 73))

        accounts.isPanelVisible = false
        try await Self.settles(host)
        accounts.isPanelVisible = true
        try await Self.settles(host)
        let next = Self.menus(host)
        #expect(Self.near(next[0], first[1]) && Self.near(next[1] - next[0], 73) && Self.near(next[2], first[2]) && Self.near(next[3], first[3]))
    }

    /// The state changes on a later turn of the main loop, and the cards then go home on a spring of 0.3 seconds at the most.
    static func settles(_ host: NSView) async throws {
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(100))
            host.layoutSubtreeIfNeeded()
        }
    }

    static func near(_ one: Double, _ other: Double) -> Bool { abs(one - other) < 3 }

    /// How far under the window's top the `…` of each card is, in the order of the list.
    static func menus(_ host: NSView) -> [Double] {
        func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
        return views(host).filter { $0 is NSPopUpButton }.map { $0.convert($0.bounds, to: host).midY }
    }
}
