import Foundation

/// Which account a reading belongs to: the app's own id for it, for an account of the app a UUID as text in upper case,
/// never a name or an address.
public struct AccountID: Hashable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }
}

/// What one poll of an account said: every limit, and when those numbers were true.
public struct Reading: Hashable, Sendable {
    public let account: AccountID
    public let at: Date
    /// One of each kind: of two of one kind, the one more used, in the place of the first.
    public let limits: [Limit]

    public init(account: AccountID, at: Date, limits: [Limit]) {
        self.account = account
        self.at = at
        self.limits = Limit.Kind.onePerKind(limits, \.kind, \.used)
    }

    public func limit(_ kind: Limit.Kind) -> Limit? {
        limits.first { $0.kind == kind }
    }
}
