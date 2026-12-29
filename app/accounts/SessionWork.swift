import Foundation
import Kit
import QotaFolioModel

/// The join of the Room to the Collector. The hub tells the app the week of each session that posts, and the
/// accounts that week falls on are asked as soon as their newest reading is 180 seconds old.
///
/// Kit says which accounts a week falls on, from the app's accounts and each one's newest reading: every
/// signed-in account of Claude while the session has said no limits, none when its limits hold no week, and
/// otherwise each whose week resets at the same minute. The Collector marks only an account it asks, so an
/// account it does not ask is left alone there.
public nonisolated enum SessionWork {
    /// Reports the session's work on the accounts its week falls on. `accounts` are the app's accounts as the
    /// catalog holds them; the newest readings are the store's.
    @MainActor
    public static func report(_ week: SessionWeek, among accounts: [AccountConfig], to store: some AccountsStoring) {
        let newest = store.readings.values.compactMap(\.last?.reading)
        let falling = SessionAccounts.falling(on: week, among: accounts.map { Kit.Account($0) }, newest: newest)
        store.reportWork(on: Set(falling.compactMap { QotaFolioModel.AccountID($0.id) }))
    }
}
