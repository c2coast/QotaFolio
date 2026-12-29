import Foundation

/// One account, as `qota status` prints it.
public nonisolated struct SurfaceAccount: Hashable, Sendable, Identifiable {
    public let id: AccountID
    /// The person's own name for the account.
    public let name: String
    public let provider: AccountProvider
    /// The order the person keeps their accounts in.
    public let order: Int
    /// The grant has lapsed, by the catalog's word. The last known numbers may still be here.
    public let needsSignIn: Bool
    public let level: AccountLevel
    /// When the numbers were true. `nil` when there are none.
    public let observedAt: Date?
    public let planName: String?

    public init(
        id: AccountID,
        name: String,
        provider: AccountProvider,
        order: Int,
        needsSignIn: Bool,
        level: AccountLevel,
        observedAt: Date?,
        planName: String?
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.order = order
        self.needsSignIn = needsSignIn
        self.level = level
        self.observedAt = observedAt
        self.planName = planName
    }
}

/// The app's accounts with their newest polls, read whole by a process outside it.
///
/// The `qota` command is a separate process. It reads the accounts and each account's newest poll
/// from the app's store, and this is that read, once, into one value.
public nonisolated struct SurfaceReading: Hashable, Sendable {
    /// The accounts, in the person's order.
    public let accounts: [SurfaceAccount]
    /// The instant the store was read.
    public let readAt: Date

    public init(accounts: [SurfaceAccount], readAt: Date) {
        self.accounts = accounts
        self.readAt = readAt
    }

    /// The latest instant any account's numbers were true at.
    public var observedAt: Date? { accounts.compactMap(\.observedAt).max() }

    /// The accounts in the person's order, each with its newest poll as `newest` gives it for the
    /// account and its provider.
    public init(
        accounts records: [AccountConfig],
        newest: (AccountID, AccountProvider) -> UsageSnapshot?,
        readAt now: Date
    ) {
        let accounts = records
            .sorted { lhs, rhs in
                lhs.displayOrder == rhs.displayOrder
                    ? lhs.id.rawValue.uuidString < rhs.id.rawValue.uuidString
                    : lhs.displayOrder < rhs.displayOrder
            }
            .map { record in
                let snapshot = newest(record.id, record.provider)
                let needsSignIn = record.authorizationState != .connected
                return SurfaceAccount(
                    id: record.id,
                    name: record.name,
                    provider: record.provider,
                    order: record.displayOrder,
                    needsSignIn: needsSignIn,
                    level: AccountLevel.make(
                        provider: record.provider,
                        needsSignIn: needsSignIn,
                        hasSetupIssue: false,
                        isWaitingForFirstReading: true,
                        snapshot: snapshot
                    ),
                    observedAt: snapshot?.fetchedAt,
                    planName: snapshot?.planName
                )
            }
        self.init(accounts: accounts, readAt: now)
    }
}
