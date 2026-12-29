import Foundation

/// Why `qota status` has no limit to print for an account. The command alone reads it, and it goes when
/// the command prints Kit's words for the whole account. The app says an account by Kit's `AccountNow`.
public nonisolated struct AccountLevel: Hashable, Sendable {
    /// Why an account has nothing to print. Each case is a different sentence to the user.
    public enum NoReading: Hashable, Sendable {
        /// Connected, polling, and the first answer has not arrived yet.
        case waitingForFirstReading
        /// The grant has lapsed. The user signs in again.
        case needsSignIn
        /// The provider answered with nothing usable, and there is no earlier number to show.
        case unavailable
        /// The account cannot be polled at all until it is repaired.
        case setupIssue
    }

    public enum State: Hashable, Sendable {
        /// Something to spend now.
        case reading
        /// A fifth or less of it can be spent now.
        case low
        /// Nothing can be spent now, whatever either window still holds.
        case spent
        /// Nothing to print. The reason says why.
        case noReading(NoReading)
    }

    /// The same fifth as `nearlyGoneAtOrBelow` in `design/tokens.json`, which this package cannot read.
    private static let lowRemainingPercent = 20

    public let state: State

    /// The level of one account, from what is known about it.
    ///
    /// - Parameters:
    ///   - provider: the account's provider. A snapshot from the other provider belongs to a
    ///     grant this row no longer holds and says nothing.
    ///   - needsSignIn: the grant has lapsed, by the catalog's word.
    ///   - hasSetupIssue: the account cannot be polled until it is repaired.
    ///   - isWaitingForFirstReading: connected and polling, no answer yet. Read only when there
    ///     is no snapshot; it decides between "waiting" and "no reading".
    ///   - snapshot: the last reading, if there is one.
    public static func make(
        provider: AccountProvider,
        needsSignIn: Bool,
        hasSetupIssue: Bool,
        isWaitingForFirstReading: Bool,
        snapshot: UsageSnapshot?
    ) -> AccountLevel {
        if needsSignIn { return AccountLevel(state: .noReading(.needsSignIn)) }
        if hasSetupIssue { return AccountLevel(state: .noReading(.setupIssue)) }

        guard let snapshot, snapshot.provider == provider else {
            return AccountLevel(state: .noReading(isWaitingForFirstReading ? .waitingForFirstReading : .unavailable))
        }

        // What can be spent right now is the tighter of the two windows.
        guard
            let weeklyWindow = snapshot.weekly ?? snapshot.session,
            let sessionWindow = snapshot.session ?? snapshot.weekly,
            let weekly = remainingPercent(fromUsedPercent: weeklyWindow.usedPercent),
            let session = remainingPercent(fromUsedPercent: sessionWindow.usedPercent)
        else {
            return AccountLevel(state: .noReading(.unavailable))
        }
        let spendableNow = min(session, weekly)
        return AccountLevel(state: spendableNow <= 0 ? .spent : spendableNow <= lowRemainingPercent ? .low : .reading)
    }
}
