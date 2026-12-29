import Foundation
import Kit

/// The name of an account's sign-in in the Keychain: `account/` and the account's id, a UUID in upper case, as every
/// version has written it. The launch's sweep deletes each item no account names, so a name in any other form would lose
/// a person's sign-in.
public nonisolated struct CredentialReference: Hashable, Sendable {
  public let rawValue: String

  /// A name read back from the Keychain, or written by hand in a test. Code that starts from an account takes the one
  /// below.
  public init(rawValue: String) { self.rawValue = rawValue }

  /// The name for an account by its id: the one spelling of a name. It answers nil for an id of any form but a UUID in
  /// upper case, because an `AccountID` is text and holds any. A caller refuses what it was asked to do on nil. It never
  /// goes on with another name, which would point the sweep at a sign-in the vault never wrote, and never stops the app,
  /// which could then not update itself.
  public init?(accountID: AccountID) {
    guard let uuid = UUID(uuidString: accountID.rawValue), uuid.uuidString == accountID.rawValue else { return nil }
    rawValue = "account/\(uuid.uuidString)"
  }
}
