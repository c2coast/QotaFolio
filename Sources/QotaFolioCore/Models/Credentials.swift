import Foundation

public nonisolated struct SecretString: Sendable, Codable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  // Redacted in every description. Without the three conformances below, interpolation,
  // String(describing:), String(reflecting:) and dump() all print the raw secret; the three of them
  // ARE the carrier (CustomReflectable required: dump/Mirror bypass the other two).
  // SecretString is Codable through a SINGLE VALUE CONTAINER, so
  // it serialises as the bare string it wraps and is byte-identical to String on every encoder — the safe field type is
  // also the cheapest one, so nothing pushes an author towards a raw String.
  public var description: String { "<redacted>" }
  public var debugDescription: String { "<redacted>" }
  public var customMirror: Mirror { Mirror(self, children: []) }
  private let rawValue: String
  public init(_ value: String) { self.rawValue = value }
  // The body returns NOTHING. A generic form that let `T` be `String` would let
  // `let raw = secret.withUnsafeRawValue { $0 }` type-check and hand back the bare secret — the wrapper defeated in one
  // expression, and invisible to the type system.
  // MEASURED, both forms: with the generic, that line binds a `String`; with this one it binds `()` and raises "expression of
  // type 'String' is unused" plus "constant inferred to have type '()'", which are build FAILURES under this project's
  // -warnings-as-errors. Every call site writes its product where the product belongs — a header, a body, a local — so the
  // secret is consumed in scope and only what was derived from it survives the closure.
  public func withUnsafeRawValue(_ body: (String) throws -> Void) rethrows { try body(rawValue) }
  public var isEmpty: Bool { rawValue.isEmpty }   // the one derived fact call sites need (every DTO validates non-emptiness); reveals nothing about the value

  // Wire transparency. A SecretString encodes and decodes exactly as the String it wraps: no wrapper key, no nesting.
  // Stored envelopes written before this type existed still decode.
  public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
  public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }

  // Byte equality, not canonical-equivalence equality: a credential is bytes, and two Unicode-equivalent spellings of a
  // token are NOT the same token. Non-short-circuiting, because one caller compares the live OAuth `state` at the loopback listener's CSRF gate.
  public static func == (lhs: SecretString, rhs: SecretString) -> Bool {
    let left = Array(lhs.rawValue.utf8)
    let right = Array(rhs.rawValue.utf8)
    guard left.count == right.count else { return false }
    var difference: UInt8 = 0
    for index in left.indices { difference |= left[index] ^ right[index] }
    return difference == 0 } }

/// A provider's sign-in as its flow returns it, once, to be kept by the vault: the two tokens, when the access token
/// runs out where the provider says, and the provider's own id for the account where its grant carries one. A refresh
/// gives an `OAuthTokenRefreshDelta` instead, which the vault merges. What a provider's grant always carries is its
/// `TokenShape`, and the vault refuses a sign-in that falls short of it.
public nonisolated struct OAuthTokenSet: Sendable, CustomStringConvertible {
  public let provider: AccountProvider
  public let accessToken: SecretString
  public let refreshToken: SecretString
  public let expiresAt: Date?
  public let account: SecretString?

  public init(provider: AccountProvider, accessToken: SecretString, refreshToken: SecretString, expiresAt: Date?, account: SecretString?) {
    (self.provider, self.accessToken, self.refreshToken, self.expiresAt, self.account) = (provider, accessToken, refreshToken, expiresAt, account)
  }

  public var description: String { "<redacted OAuthTokenSet>" } }

/// What the vault hands a caller: the access half of one revision of a sign-in, and the provider's own id for the
/// account where its grant carries one. The refresh token never leaves the vault.
public nonisolated struct ValidAccessToken: Sendable, CustomStringConvertible {
  public let provider: AccountProvider
  public let accessToken: SecretString
  public let account: SecretString?
  /// Read at the poller's gate after a 401, to ask for a refresh of exactly this revision.
  public let revision: CredentialRevision

  public init(provider: AccountProvider, accessToken: SecretString, account: SecretString?, revision: CredentialRevision) {
    (self.provider, self.accessToken, self.account, self.revision) = (provider, accessToken, account, revision)
  }

  public var description: String { "<redacted ValidAccessToken>" } }

/// The shape of a provider's sign-in in the vault, as its folder's `provider.json` says it: the key under which an
/// envelope keeps when the access token runs out, whether every grant says so, the key under which it keeps the
/// provider's own id for the account when the grant carries one, and how long a sign-in goes before the vault
/// refreshes it whatever its access token says. An envelope's keys never change once one holds them, so that
/// version 1.4.0 reads what a later build writes.
public nonisolated struct TokenShape: Sendable, Equatable {
  public let expiryKey: String
  public let alwaysExpires: Bool
  public let accountKey: String?
  public let refreshAfter: TimeInterval?

  public init(expiryKey: String, alwaysExpires: Bool, accountKey: String?, refreshAfter: TimeInterval?) {
    (self.expiryKey, self.alwaysExpires, self.accountKey, self.refreshAfter) = (expiryKey, alwaysExpires, accountKey, refreshAfter)
  }
}
