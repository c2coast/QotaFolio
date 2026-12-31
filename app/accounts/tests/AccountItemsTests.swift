import Kit
@testable import QotaFolioKit
import Testing

/// The three lists that offer what can be done to an account, and the words. The lists stand for pictures: no menu can be drawn
/// with nothing on screen. Each is written by hand from the menus of version 1.31.0, one string for each item: its title, its
/// symbol after a slash, `red` for one that destroys, and `dimmed`.
@Suite("What a menu offers for an account")
struct AccountItemsTests {
    static func written(_ item: AccountItem) -> String {
        item.title + (item.symbol.map { " / \($0)" } ?? "") + (item.isDestructive ? ", red" : "") + (item.mayBePressed ? "" : ", dimmed")
    }

    static func items(_ place: Int, of count: Int, unreadable: Bool = false, signIn: Bool = false) -> AccountItems {
        AccountItems(place: place, count: count, listIsUnreadable: unreadable, signInIsOpen: signIn)
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let items: AccountItems
        let panel: [[String]]
        let settings: [[String]]
        let spoken: [String]
    }

    static let cases = [
        Case(testDescription: "one between two others", items: items(1, of: 3),
             panel: [["Rename… / pencil", "Reconnect… / key.fill"],
                     ["Move to Top / arrow.up.to.line", "Move Up / arrow.up", "Move Down / arrow.down"], ["Remove Account / trash, red"]],
             settings: [["Rename…", "Reconnect…"], ["Move to Top"], ["Remove Account, red"]],
             spoken: ["Remove Account, red", "Move Down", "Move Up", "Move to Top", "Reconnect…", "Rename…"]),
        Case(testDescription: "the first", items: items(0, of: 3),
             panel: [["Rename… / pencil", "Reconnect… / key.fill"],
                     ["Move to Top / arrow.up.to.line, dimmed", "Move Up / arrow.up, dimmed", "Move Down / arrow.down"], ["Remove Account / trash, red"]],
             settings: [["Rename…", "Reconnect…"], ["Move to Top, dimmed"], ["Remove Account, red"]],
             spoken: ["Remove Account, red", "Move Down", "Reconnect…", "Rename…"]),
        Case(testDescription: "the last", items: items(2, of: 3),
             panel: [["Rename… / pencil", "Reconnect… / key.fill"],
                     ["Move to Top / arrow.up.to.line", "Move Up / arrow.up", "Move Down / arrow.down, dimmed"], ["Remove Account / trash, red"]],
             settings: [["Rename…", "Reconnect…"], ["Move to Top"], ["Remove Account, red"]],
             spoken: ["Remove Account, red", "Move Up", "Move to Top", "Reconnect…", "Rename…"]),
        Case(testDescription: "the only one, while a sign-in is open", items: items(0, of: 1, signIn: true),
             panel: [["Rename… / pencil", "Reconnect… / key.fill, dimmed"],
                     ["Move to Top / arrow.up.to.line, dimmed", "Move Up / arrow.up, dimmed", "Move Down / arrow.down, dimmed"], ["Remove Account / trash, red"]],
             settings: [["Rename…", "Reconnect…, dimmed"], ["Move to Top, dimmed"], ["Remove Account, red"]],
             spoken: ["Remove Account, red", "Rename…"]),
        Case(testDescription: "one of a list that cannot be read", items: items(1, of: 3, unreadable: true),
             panel: [["Rename… / pencil, dimmed", "Reconnect… / key.fill, dimmed"],
                     ["Move to Top / arrow.up.to.line, dimmed", "Move Up / arrow.up, dimmed", "Move Down / arrow.down, dimmed"], ["Remove Account / trash, red, dimmed"]],
             settings: [["Rename…, dimmed", "Reconnect…, dimmed"], ["Move to Top, dimmed"], ["Remove Account, red, dimmed"]],
             spoken: []),
    ]

    @Test("The card's menu has each item with its symbol, and dims what cannot be done", arguments: cases)
    func panel(_ expected: Case) {
        #expect(expected.items.panelMenu.map { $0.map(Self.written) } == expected.panel)
    }

    @Test("Settings' menu has no symbols, no Move Up and no Move Down", arguments: cases)
    func settings(_ expected: Case) {
        #expect(expected.items.settingsMenu.map { $0.map(Self.written) } == expected.settings)
    }

    @Test("VoiceOver's actions on a line leave out what cannot be done, and are written last to first", arguments: cases)
    func spoken(_ expected: Case) {
        #expect(expected.items.spoken.map(Self.written) == expected.spoken)
    }

    /// What the panel and Settings say differently is here side by side, so that neither takes the other's words.
    @Test("The words that both places say, and those that each says for itself")
    func words() {
        let work = Account(id: AccountID("A"), provider: .anthropic, name: "Work", order: 0, status: .connected, identity: nil)
        #expect(AccountActionWords.add == "Add Account…")
        #expect(AccountActionWords.removalQuestion(work) == "Remove Work?")
        #expect(AccountActionWords.removalPromise == "Its saved sign-in and its usage history will be deleted from this Mac. Adding the account again does not bring the history back. Where the provider allows it, QotaFolio also ends the permission it created for itself. Your account is not touched and no other app is signed out.")
        #expect(AccountActionWords.renamed(to: "Office") == "Renamed to Office")
        #expect(AccountActionWords.moreActions(for: "Work") == "More actions for Work")
        #expect([AccountActionWords.Panel.rename, AccountActionWords.Settings.rename] == ["Rename account", "Rename Account"])
        #expect([AccountActionWords.Panel.remove, AccountActionWords.Settings.remove] == ["Remove", "Remove Account"])
        #expect([AccountActionWords.Panel.moreActions, AccountActionWords.Settings.moreActions]
            == ["More actions", "Rename, reconnect, move to top, remove"])
    }
}
