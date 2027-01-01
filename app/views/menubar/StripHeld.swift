import Foundation
import Kit

// The strip from what the app holds at a moment. The menu bar's item, the picture tool and the tests of the recordings all make
// theirs here, so what a battery says in a test or a picture is what it says in the menu bar.

extension Strip {
    /// The whole strip. `state` is how the list of accounts stands, `accounts` is the list with the hidden ones in it, and `visible`
    /// is those that are shown, in the panel's order. `words` holds the moment, and the person's language and time zone.
    ///
    /// A list that is missing was never written. It counts as one that was read, so `accounts` alone says whether the strip has any.
    init(
        of state: CatalogLoadState, accounts: [Account], visible: [Account],
        readings: AccountReadings, askings: AccountAskings, shows: StripShows, words: TimeWords
    ) {
        let list: List = switch state {
        case .loading: .loading
        case .unreadable: .unreadable
        case .missing, .loaded: accounts.isEmpty ? .empty : .filled
        }
        self.init(list, visible: visible, session: shows == .session) {
            AccountNow($0, readings: readings[$0.id] ?? [], asked: askings[$0.id], words: words)
        }
    }

    /// When the strip's words stop being true without another poll: the soonest reset of a limit that an account with a battery
    /// last read, after which Kit says that the limit has reset. Nil when no reset is ahead.
    ///
    /// Every limit of the reading counts, one that the batteries never name too, and so does an account that needs a sign-in, whose
    /// battery says nothing of its limits. `StripHeldTests` holds both as they are today.
    static func nextReset(of visible: [Account], readings: AccountReadings, after now: Date) -> Date? {
        visible.prefix(most).compactMap { readings[$0.id]?.last?.reading }
            .flatMap(\.limits)
            .compactMap { $0.resets?.instant }
            .filter { $0 > now }
            .min()
    }
}
