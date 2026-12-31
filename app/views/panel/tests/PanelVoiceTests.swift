import Kit
@testable import QotaFolioKit
import Testing

/// What the open panel says of its own accord. A row is a thing that happens and what a person then hears. What each sentence
/// says is held by the tests of `ConnectedWord` and `RefreshSentence`.
@Suite("What the open panel says by itself")
struct PanelVoiceTests {
    static let work = AccountID("work"), home = AccountID("home")
    static let moments: [PanelVoice.Moment] = [
        .made, .shown, .hidden, .connectedWord(waits: true), .connectedWord(waits: false), .refresh,
        .step(was: false, isThere: true), .step(was: true, isThere: true), .step(was: true, isThere: false),
    ]

    // MARK: - An account is connected

    @Test("The open panel asks for the word of a connected account when it is made, when it is shown and when the word comes, and at no other moment")
    func asksForTheWord() {
        #expect(Self.moments.filter { PanelVoice.asksForConnectedWord(at: $0, isVisible: true) } == [.made, .shown, .connectedWord(waits: true)])
    }

    @Test("A panel that is away never asks, so the word waits for its next opening", arguments: moments)
    func leavesTheWord(moment: PanelVoice.Moment) {
        #expect(!PanelVoice.asksForConnectedWord(at: moment, isVisible: false))
    }

    @Test("Layout changed is said before the account is said to be connected, and one that is gone from the list is Account")
    func connected() {
        #expect(PanelVoice.connected("Work", isHidden: false) == [.layoutChanged, .sentence("Work connected")])
        #expect(PanelVoice.connected(nil, isHidden: false) == [.layoutChanged, .sentence("Account connected")])
    }

    @Test("Nothing at all is said of a hidden account, though its word was taken")
    func connectedHidden() {
        #expect(PanelVoice.connected("Work", isHidden: true).isEmpty)
    }

    // MARK: - A Refresh is over

    static func end(_ refresh: ManualRefreshActivity?, at moment: PanelVoice.Moment, isVisible: Bool = true, saidLast: UInt64? = nil) -> PanelVoice.RefreshEnd? {
        PanelVoice.end(of: refresh, at: moment, isVisible: isVisible, saidLast: saidLast, shown: [work])
    }

    @Test("A Refresh that ends while the panel shows is said, once")
    func refreshEnds() {
        let done = ManualRefreshActivity.completed(id: 7, read: [Self.work])
        #expect(Self.end(done, at: .refresh) == PanelVoice.RefreshEnd(id: 7, saying: .sentence("Usage updated")))
        #expect(Self.end(done, at: .refresh, saidLast: 6)?.id == 7)
        #expect(Self.end(done, at: .refresh, saidLast: 7) == nil)
    }

    @Test("Nothing is said when a Refresh begins, when it is forgotten, and when it ends with the panel away")
    func refreshUnsaid() {
        #expect(Self.end(.inProgress(id: 7), at: .refresh) == nil)
        #expect(Self.end(nil, at: .refresh) == nil)
        #expect(Self.end(.completed(id: 7, read: [Self.work]), at: .refresh, isVisible: false) == nil)
    }

    /// Of two accounts the panel shows one. The other, which is hidden, was not read, and is not spoken of.
    @Test("The end of a Refresh speaks of the accounts that the panel shows")
    func refreshOfTheShown() {
        let done = ManualRefreshActivity.completed(id: 7, read: [Self.home])
        #expect(Self.end(done, at: .refresh)?.saying == .sentence("Refresh completed with 1 accounts unavailable; cached data shown"))
        #expect(PanelVoice.end(of: done, at: .refresh, isVisible: true, saidLast: nil, shown: [Self.home])?.saying == .sentence("Usage updated"))
        #expect(PanelVoice.end(of: done, at: .refresh, isVisible: true, saidLast: nil, shown: [])?.saying == .sentence("Refresh completed. No accounts are visible."))
    }

    /// The odd pair. Refresh Now is in the batteries' menu too, so a Refresh can end while the panel is away. The opening that makes
    /// the content says it, and a later opening does not. The record has both, in
    /// `open-panel-a-refresh-that-ended-while-the-panel-was-away`.
    @Test("Odd: a Refresh that ended while the panel was away is said at the panel's first opening of a launch, and at no later one")
    func refreshEndedAway() {
        let done = ManualRefreshActivity.completed(id: 7, read: [Self.work])
        #expect(Self.moments.filter { Self.end(done, at: $0) != nil } == [.made, .refresh])
    }

    // MARK: - A sign-in is over

    @Test("Layout changed is said when a sign-in's step goes and none comes, while the panel shows, and at no other moment")
    func stepWent() {
        #expect(Self.moments.filter { PanelVoice.stepWent(at: $0, isVisible: true) == [.layoutChanged] } == [.step(was: true, isThere: false)])
        #expect(Self.moments.allSatisfy { PanelVoice.stepWent(at: $0, isVisible: false).isEmpty })
    }
}
