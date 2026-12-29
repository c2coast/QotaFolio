import Kit
import QotaFolioCore

/// Which accounts the strip shows, and what it says of each. The menu bar's item hands in what the app
/// holds at a moment, and draws and speaks the strip that comes back, so a test reads what the
/// batteries say with no menu bar.
nonisolated extension Strip {
    /// The strip of the `visible` accounts, a part of `accounts` in the panel's order, or the one
    /// sentence that says why there is none to show.
    ///
    /// Kit says an account with a reading, and one whose newest asking failed, so the hover and the
    /// voice give its reason as the card does. `AccountLevel`, from the account's snapshot and status,
    /// says why any other has nothing to draw.
    public init(list: CatalogLoadState, accounts: [AccountConfig], visible: [AccountConfig],
                readings: AccountReadings, askings: AccountAskings,
                snapshots: [QotaFolioModel.AccountID: UsageSnapshot], statuses: [QotaFolioModel.AccountID: AccountPollStatus],
                shows: StripShows, words: TimeWords) {
        switch list {
        case .unreadable:
            self.init(saying: "QotaFolio can't read its saved accounts. Open QotaFolio for details.")
        case .loading:
            self.init(saying: "Loading remaining quota.")
        case .missing, .loaded:
            if accounts.isEmpty {
                self.init(saying: "No accounts configured. Open QotaFolio to add one.")
            } else if visible.isEmpty {
                self.init(saying: "No accounts are visible. Open Settings to show one.")
            } else {
                self.init(visible.map { account in
                    let level = AccountLevel.make(account: account, snapshot: snapshots[account.id], status: statuses[account.id])
                    if let said = AccountNow(readings: readings[account.id] ?? [], asked: askings[account.id], words: words),
                       level.hasReading || said.failed != nil {
                        return .now(name: account.name, said)
                    }
                    return Self.quiet(account.name, level.state)
                }, session: shows == .session)
            }
        }
    }

    /// An account with nothing to draw, in the hover's line and the spoken sentence.
    private static func quiet(_ name: String, _ state: AccountLevel.State) -> Account {
        switch state {
        case .noReading(.needsSignIn):
            .quiet(line: "\(name) — needs sign-in", sentence: "\(name) needs sign-in.")
        case .noReading(.unavailable):
            .quiet(line: "\(name) — no reading", sentence: "\(name) has no reading.")
        case .noReading(.setupIssue):
            .quiet(line: "\(name) — setup issue", sentence: "\(name) has a setup issue.")
        case .noReading(.waitingForFirstReading), .reading, .low, .spent:
            .quiet(line: "\(name) — waiting for its first reading", sentence: "\(name) has no reading yet.")
        }
    }
}
