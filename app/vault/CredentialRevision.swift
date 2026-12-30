import Foundation

public nonisolated struct CredentialRevision: RawRepresentable, Codable, Hashable, Sendable { public let rawValue: UUID; public init(rawValue: UUID) { self.rawValue = rawValue } }

/// A refused revision is text in Kit's `Account.Status`, as the store holds it, and a `CredentialRevision` wherever it
/// meets the vault's. Two of them are compared as revisions, never as text, because text has a case and a UUID has none:
/// a refused sign-in taken for a later one would be reported connected.
extension CredentialRevision {
  /// The revision the store holds as this text, or nil when the text is no UUID.
  init?(stored: String) {
    guard let uuid = UUID(uuidString: stored) else { return nil }
    self.init(rawValue: uuid)
  }

  /// The revision as the store holds it: the UUID in upper case.
  var stored: String { rawValue.uuidString }
}
