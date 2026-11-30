import Foundation

/// A provider's answer that its parser could not read: the bytes as they came, and why, in a few words.
/// The asking it ends has no reading. The Recorder keeps the bytes, so a later parser reads the past again.
public struct ParseFailure: Error, Hashable, Sendable, CustomStringConvertible {
    /// The answer, byte for byte.
    public let sent: Data
    /// What the parser could not read, such as "the answer holds no limit".
    public let reason: String

    public init(_ sent: Data, _ reason: String) {
        (self.sent, self.reason) = (sent, reason)
    }

    public var description: String { "\(reason), in an answer of \(sent.count) bytes" }
}
