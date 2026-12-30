@testable import QotaFolioKit
import SwiftUI
import Testing

/// The list knows its own scroll view by a mark among its cards, and gives up a travel for that scroll view's word alone.
/// If the mark stopped finding a scroll view, as a later macOS might make it, no scroll of a person's would give up a
/// travel, and the list would run against his hand with nothing to say so. So the list is laid out here, with no window,
/// and asked.
@Suite("The list finds its own scroll view")
@MainActor struct ListMarkTests {
    @Test("The mark among the cards is enclosed by a scroll view once the list is laid out")
    func markIsEnclosed() {
        let scroll = CardScroll()
        let host = NSHostingView(rootView: ScrollingCards(scroll: scroll) { Color.clear.frame(height: 2000) })
        host.frame = CGRect(x: 0, y: 0, width: 400, height: 700)
        host.layoutSubtreeIfNeeded()
        #expect(scroll.mark?.enclosingScrollView != nil)
    }
}
