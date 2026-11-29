import Foundation

/// One asking of a provider for an account's usage: when it was asked, what made the app ask, how
/// long it took, and how it ended. A failed asking ends in no reading and a reason, never in a
/// number.
public struct Asking: Hashable, Sendable {
    public let account: AccountID
    public let at: Date
    public let trigger: Trigger
    public let took: Duration
    public let outcome: Outcome

    public init(account: AccountID, at: Date, trigger: Trigger, took: Duration, outcome: Outcome) {
        (self.account, self.at, self.trigger, self.took, self.outcome) = (account, at, trigger, took, outcome)
    }

    /// What made the app ask. Each raw value is the word the Recorder keeps.
    public enum Trigger: String, Hashable, Sendable, CaseIterable {
        case scheduled, panelOpened, wake, networkRestored, manual, accountAdded, contextChanged
    }

    public enum Outcome: Hashable, Sendable {
        case reading(SentReading)
        case noReading(NoReading)
    }
}

/// Why an asking ended with no reading. A closed set: each raw value is the word the Recorder keeps,
/// and the app says each case in its own sentence.
public enum NoReading: String, Hashable, Sendable, CaseIterable {
    /// The provider refused for now, for too many askings.
    case rateLimited
    /// The provider or the network did not answer.
    case unavailable
    /// The provider answered with something the app could not read.
    case unreadableAnswer
    /// The provider refused the sign-in after it was renewed.
    case signInRefused
    /// The account needs a new sign-in, so the app did not ask.
    case needsSignIn
    /// The sign-in could not be read from the Keychain.
    case signInUnreadable
    /// The Keychain could not be reached for now.
    case keychainUnavailable
    /// The account is set up in a way the provider cannot be asked with.
    case misconfigured
    /// The app stopped the asking before it ended.
    case cancelled
}
