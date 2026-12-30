import CryptoKit
import Foundation
import Kit

public nonisolated enum DiagOperation: String, Sendable { case performStore, refresh, revoke, profileGET, deviceAuthStart, deviceAuthPoll, exchange, keychainRead, keychainWrite, catalogLoad, catalogPersist, removal, reconcile, quiesce, endpointAdmission }

public nonisolated enum DiagOutcome: String, Sendable { case ok, transient, permanent, refused, contractViolation }

/// One line of the log, made only of values that are safe to print: closed codes, numbers, a revision, a hashed
/// account, and the provider's own refusal kept as `OAuthRefusal` keeps it. No token and no part of one has a field.
public nonisolated struct DiagEvent: Sendable {
  public let provider: Provider?; public let operation: DiagOperation; public let outcome: DiagOutcome; public let host: String?; public let path: String?; public let httpStatus: Int?; public let durationMS: Int?; public let sizeBucket: Int?; public let machineErrorCode: StaticString?; public let revision: CredentialRevision?; public let accountHash: String?
  /// Where a new token set stands in its account's lineage, on the line that stores one.
  public let lineage: DiagLineage?
  /// What the provider said when it refused a refresh.
  public let refusal: OAuthRefusal?
  /// The old file that a removal could not clean, or deleted as damaged.
  public let file: DiagFile?
  /// Why a step of a removal failed, in the words of the system, of SQLite or of this app. No path, no id, and nothing that
  /// a file or the store holds.
  public let reason: String?
  public init(provider: Provider?, operation: DiagOperation, outcome: DiagOutcome, host: String? = nil, path: String? = nil, httpStatus: Int? = nil, durationMS: Int? = nil, sizeBucket: Int? = nil, machineErrorCode: StaticString? = nil, revision: CredentialRevision? = nil, accountHash: String? = nil, lineage: DiagLineage? = nil, refusal: OAuthRefusal? = nil, file: DiagFile? = nil, reason: String? = nil) { self.provider = provider; self.operation = operation; self.outcome = outcome; self.host = host; self.path = path; self.httpStatus = httpStatus; self.durationMS = durationMS; self.sizeBucket = sizeBucket; self.machineErrorCode = machineErrorCode; self.revision = revision; self.accountHash = accountHash; self.lineage = lineage; self.refusal = refusal; self.file = file; self.reason = reason }
}

/// One of version 1.0.0's files: its name, and in which of the two places it is.
public nonisolated struct DiagFile: Sendable, Equatable {
  public let name: String
  public let place: Place
  public init(name: String, place: Place) { self.name = name; self.place = place }

  /// The App Group's folder, or the older one in the sandbox container.
  public enum Place: String, Sendable { case appGroup, sandbox }
}

/// How the unified log keeps a line: `.info` in memory only, `.kept` at the default level, which the log persists, and
/// `.error`.
public nonisolated enum DiagLevel: Sendable { case info, kept, error }

/// A new token set's place in its account's lineage: the revision it replaced, none for a sign-in, and when its access
/// token runs out, none when the provider did not say. With the line's own `revision`, it links each rotation to the
/// one before, so a refused revision can be read as one this app had already rotated, or as the newest it held.
public nonisolated struct DiagLineage: Sendable, Equatable {
  public let parent: CredentialRevision?
  public let expiresAt: Date?
  public init(parent: CredentialRevision?, expiresAt: Date?) { self.parent = parent; self.expiresAt = expiresAt }
}

public nonisolated extension DiagEvent {
  /// The level is how much the line matters, not whether the operation failed.
  ///
  /// `.info` is a memory-only level: `log show` reads the persisted store, so an `.info` line is gone by the time anyone
  /// looks. That is right for a poll, which happens every few minutes and whose last result is on screen anyway. A line
  /// that stores a new token set, a sign-in or a rotation, is a link of the account's lineage: rare, and read after the
  /// fact, when a refresh is refused. So it is kept.
  var level: DiagLevel {
    switch outcome {
    case .ok: lineage == nil ? .info : .kept
    case .transient, .refused: .kept
    case .permanent, .contractViolation: .error
    }
  }

  /// The line as the log writes it: every field, `none` when it is absent, then the lineage and the refusal when the
  /// event has them. The refusal's fields are in quotes, which `OAuthRefusal` keeps them from closing.
  var line: String {
    func text(_ value: String?) -> String { value ?? "none" }
    var line = "provider=\(text(provider?.rawValue)) operation=\(operation.rawValue) outcome=\(outcome.rawValue)"
      + " host=\(text(host)) path=\(text(path)) status=\(text(httpStatus.map(String.init))) duration_ms=\(text(durationMS.map(String.init)))"
      + " size_bucket=\(text(sizeBucket.map(String.init))) code=\(text(machineErrorCode?.description))"
      + " revision=\(text(revision?.rawValue.uuidString)) account=\(text(accountHash))"
    if let lineage {
      line += " from=\(text(lineage.parent?.rawValue.uuidString)) expires=\(text(lineage.expiresAt?.formatted(.iso8601)))"
    }
    if let file { line += " file=\"\(file.name)\" place=\(file.place.rawValue)" }
    if let reason { line += " reason=\"\(reason)\"" }
    if let refusal {
      func words(_ words: OAuthRefusal.Words?) -> String {
        switch words {
        case .said(let said)?: "\"\(said)\""
        case .withheld?: "withheld"
        case nil: "none"
        }
      }
      line += " error=\(words(refusal.error)) error_description=\(words(refusal.description))"
    }
    return line
  }
}

public nonisolated protocol RedactingLog: Sendable { func emit(_ event: DiagEvent) }

public nonisolated func redactedAccountHash(_ id: AccountID) -> String {
  var input = Data(AccountHashRedaction.processSalt)
  input.append(contentsOf: id.rawValue.utf8)

  let digest = SHA256.hash(data: input)
  var hexadecimal = [UInt8]()
  hexadecimal.reserveCapacity(AccountHashRedaction.digestByteCount * 2)
  for byte in digest.prefix(AccountHashRedaction.digestByteCount) {
    hexadecimal.append(AccountHashRedaction.hexAlphabet[Int(byte >> 4)])
    hexadecimal.append(AccountHashRedaction.hexAlphabet[Int(byte & 0x0f)])
  }
  return String(decoding: hexadecimal, as: UTF8.self)
}   // OURS: body

private nonisolated enum AccountHashRedaction {
  static let digestByteCount = 12
  static let hexAlphabet = Array("0123456789abcdef".utf8)
  static let processSalt: [UInt8] = {
    var generator = SystemRandomNumberGenerator()
    return (0..<32).map { _ in
      UInt8.random(in: .min ... .max, using: &generator)
    }
  }()
}

public nonisolated func diagnosticSizeBucket(forByteCount byteCount: Int) -> Int { precondition(byteCount >= 0); guard byteCount > 0 else { return 0 }; var upperBound = 1024; while upperBound < byteCount { let (next, overflow) = upperBound.multipliedReportingOverflow(by: 4); if overflow { return Int.max }; upperBound = next }; return upperBound }
