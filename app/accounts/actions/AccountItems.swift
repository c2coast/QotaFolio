import Kit

/// One thing that a menu, or VoiceOver's actions on a line, offers to do to an account.
nonisolated struct AccountItem: Equatable, Sendable, Identifiable {
    enum Action: Hashable, Sendable {
        case rename, reconnect, moveToTop, moveUp, moveDown, remove
    }

    let action: Action
    let title: String
    /// The SF Symbol before the title, or nil in a list that draws none.
    let symbol: String?
    let isDestructive: Bool
    let mayBePressed: Bool

    var id: Action { action }
}

/// What can be done to one account now, and the three lists that offer it: the menu of a card in the panel, VoiceOver's
/// actions on a card of one line, and the menu of a row in Settings. Each list has its own items, symbols and order. A view
/// draws the list and does what an item says, so a test of the list stands for a picture of the menu, which macOS draws in a
/// window of its own.
///
/// `AccountPresses.items` makes one, from the account's place among the accounts that the menu's place shows.
nonisolated struct AccountItems: Equatable, Sendable {
    /// The account's place, from 0, among those that are shown, and how many those are.
    let place: Int
    let count: Int
    /// A list that cannot be read takes no change, so nothing can be done to an account of it.
    let listIsUnreadable: Bool
    /// One sign-in goes at a time, so no other can begin.
    let signInIsOpen: Bool

    /// The menu of a card in the panel, in groups with a line between them: the `…`, a right-click and Control-Return.
    var panelMenu: [[AccountItem]] {
        [[self[.rename], self[.reconnect]], [self[.moveToTop], self[.moveUp], self[.moveDown]], [self[.remove]]]
    }

    /// The menu of a row in Settings, in groups. It has no symbols, and no Move Up and Move Down, which are the row's two
    /// arrows. Settings dims the whole `…` while the list is unreadable, where the panel dims each item.
    var settingsMenu: [[AccountItem]] {
        [[plain(.rename), plain(.reconnect)], [plain(.moveToTop)], [plain(.remove)]]
    }

    /// VoiceOver's actions on a card of one line, which draws no menu. Only what can be done now is among them. They are
    /// written last to first, because macOS hands VoiceOver the last one first, and Remove Account must not lead.
    var spoken: [AccountItem] {
        [plain(.remove), plain(.moveDown), plain(.moveUp), plain(.moveToTop), plain(.reconnect), plain(.rename)].filter(\.mayBePressed)
    }

    /// One item with its symbol. Settings' two arrows are Move Up and Move Down.
    subscript(action: AccountItem.Action) -> AccountItem {
        let (title, symbol) = switch action {
        case .rename: ("Rename…", "pencil")
        case .reconnect: ("Reconnect…", "key.fill")
        case .moveToTop: ("Move to Top", "arrow.up.to.line")
        case .moveUp: ("Move Up", "arrow.up")
        case .moveDown: ("Move Down", "arrow.down")
        case .remove: ("Remove Account", "trash")
        }
        return AccountItem(action: action, title: title, symbol: symbol, isDestructive: action == .remove, mayBePressed: mayBePressed(action))
    }

    private func plain(_ action: AccountItem.Action) -> AccountItem {
        let item = self[action]
        return AccountItem(action: action, title: item.title, symbol: nil, isDestructive: item.isDestructive, mayBePressed: item.mayBePressed)
    }

    private func mayBePressed(_ action: AccountItem.Action) -> Bool {
        guard !listIsUnreadable else { return false }
        return switch action {
        case .rename, .remove: true
        case .reconnect: !signInIsOpen
        case .moveToTop, .moveUp: place > 0
        case .moveDown: place < count - 1
        }
    }
}
