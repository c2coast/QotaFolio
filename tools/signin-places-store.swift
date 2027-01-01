import Foundation
import Kit
@testable import QotaFolioKit

// The polling on the bench of tools/signin-places. It asks no provider. It hands out what a scenario says it has read of each
// account, writes down when it is told that the panel shows, and each Retry and Refresh, and ends a Refresh when the scenario
// says. A Refresh ends first and its numbers follow, as in the app's store, which hands them out once they are written.

/// The afternoon of a scenario whose accounts have numbers: Thursday, 17 December 2026, five past two in London, and
/// half a minute on, so that a card says the same minute from the scenario's beginning to its end.
enum Afternoon {
    static let moment = Date(timeIntervalSince1970: 1_797_516_300)
    static let now = moment.addingTimeInterval(30)
    static let zone = TimeZone(identifier: "Europe/London")!
    /// Friday at one, when the week ends that an account is in.
    static let weekEnds = moment.addingTimeInterval(22 * 3600 + 55 * 60)
    /// A quarter to five the same day.
    static let sessionEnds = moment.addingTimeInterval(2 * 3600 + 40 * 60)
}

/// What the store holds of one account when a scenario begins. The week went up evenly from its start to the last reading.
struct Usage {
    var week = 0.0
    var session: Double?
    var plan: String?
    /// How long before the scenario's moment the last reading came, or nil for an account that was never read.
    var lastRead: TimeInterval?
    /// Why the newest asking, at the scenario's moment, brought no reading.
    var failed: NoReading?
    /// When the session ends, where there is one.
    var sessionEnds = Afternoon.sessionEnds

    func readings(of account: AccountID) -> [SentReading] {
        guard let lastRead else { return [] }
        let begins = Afternoon.weekEnds.addingTimeInterval(-7 * 86_400)
        let last = Afternoon.moment.addingTimeInterval(-lastRead).timeIntervalSince(begins)
        return stride(from: last, through: 0, by: -3 * 3600).reversed().map { since in
            guard since < last else { return reading(of: account, at: begins.addingTimeInterval(last)) }
            let limit = SentReading.Limit(kind: .week, used: week * since / last, resets: Afternoon.weekEnds)
            return SentReading(account: account, at: begins.addingTimeInterval(since), limits: [limit], plan: plan)
        }
    }

    /// The one reading that these numbers are, at a moment.
    func reading(of account: AccountID, at moment: Date) -> SentReading {
        var limits = [SentReading.Limit(kind: .week, used: week, resets: Afternoon.weekEnds)]
        if let session { limits.append(.init(kind: Limit.Kind(model: nil, period: .session), used: session, resets: sessionEnds)) }
        return SentReading(account: account, at: moment, limits: limits, plan: plan)
    }

    func asking(of account: AccountID) -> Asking? {
        let outcome = failed.map(Asking.Outcome.noReading) ?? readings(of: account).last.map(Asking.Outcome.reading)
        let at = failed == nil ? Afternoon.moment.addingTimeInterval(-(lastRead ?? 0)) : Afternoon.moment
        return outcome.map { Asking(account: account, at: at, trigger: .scheduled, took: .seconds(1), outcome: $0) }
    }
}

/// The polling, which on the bench is told whether the panel shows and what a person asks of it.
@MainActor @Observable final class ToldStore: AccountsStoring {
    @ObservationIgnored private let record: Record
    @ObservationIgnored private let catalog: any AccountCataloging
    private var visible = false
    /// The panel's views read it, and so does the rule of when an update waits, which speaks no word.
    var isPanelVisible: Bool {
        record.reading = .panel
        return visible
    }
    private(set) var readings: AccountReadings = [:]
    private(set) var askings: AccountAskings = [:]
    private(set) var manualRefresh: ManualRefreshActivity?
    @ObservationIgnored private var refreshes: UInt64 = 0

    init(on record: Record, _ catalog: any AccountCataloging) { (self.record, self.catalog) = (record, catalog) }

    func setPanelVisible(_ visible: Bool) {
        record.call("store.setPanelVisible(\(visible))")
        guard visible != self.visible else { return }
        self.visible = visible
    }

    var hasAccount: Bool { !catalog.accounts.isEmpty }
    func start() {}
    func stop() {}
    func reconcile(accounts: [Account], reauthenticated: [AccountID: CredentialRevision]) {}
    func forgetHistory(_ id: AccountID, after: @escaping @MainActor @Sendable () async -> Void, then: @escaping @MainActor () -> Void) {}
    func reportWork(on accounts: Set<AccountID>) {}

    func requestRefresh(_ id: AccountID) {
        record.call("store.requestRefresh(\(catalog.accounts.first { $0.id == id }?.name ?? "an account that is gone"))")
    }

    /// A Refresh is under way at once, as the app's store has it, until the scenario ends it.
    func requestRefreshAll() {
        record.call("store.requestRefreshAll()")
        if case .inProgress = manualRefresh { return }
        refreshes += 1
        manualRefresh = .inProgress(id: refreshes)
    }

    // MARK: - What the scenario says of it

    func holds(_ usage: Usage, of id: AccountID) {
        readings[id] = usage.readings(of: id)
        askings[id] = usage.asking(of: id)
    }

    /// Every account's part of the Refresh has ended, and these were read. What they were read as is not handed out yet.
    func refreshEnds(read: Set<AccountID>) { manualRefresh = .completed(id: refreshes, read: read) }

    /// What the newest Refresh brought of an account is written, and handed out: a reading beside those before it, or why there
    /// is none. It is a few seconds past the minute that the panel's clock last struck, so a card that was said at that minute
    /// would leave it out.
    func hands(out newest: Usage, of id: AccountID) {
        let at = Afternoon.moment.addingTimeInterval(5 * Double(refreshes))
        let reading = newest.failed == nil ? newest.reading(of: id, at: at) : nil
        if let reading { readings[id, default: []].append(reading) }
        let outcome = newest.failed.map(Asking.Outcome.noReading) ?? .reading(reading!)
        askings[id] = Asking(account: id, at: at, trigger: .manual, took: .seconds(1), outcome: outcome)
    }

    /// Five seconds after its end the store forgets the Refresh.
    func forgetsRefresh() { manualRefresh = nil }
}
