import Foundation
import Kit
import OSLog
import Store

/// Each account's readings, as the provider sent them, in time order, the newest poll last. Keyed by
/// the app's account.
public typealias AccountReadings = [AccountID: [SentReading]]

/// Each account's newest asking, as the store holds it, keyed by the app's account. Kit says from it
/// whether the account's newest asking brought no reading, and why.
public typealias AccountAskings = [AccountID: Asking]

/// The polling store's side of the Recorder: every settled poll goes in as an asking, each account's
/// readings and its newest asking come back out of the store, and the store hears that the app is
/// watching.
///
/// Every call but `close()` returns at once. The writes are chained in the order they were made, so an account's
/// readings are read back after its own asking went in and after any earlier forgetting, and the
/// Recorder runs each on its own queue. A write that fails is logged and costs that one asking: the
/// card already shows the poll, and the next asking is recorded as if nothing happened.
@MainActor
public final class UsageRecord {
    private let recorder: Recorder
    private let now: @Sendable () -> Date
    private let log: Logger

    /// Where each account's readings and newest asking go. `AccountsStore` sets this and publishes
    /// what arrives.
    public var onPublish: (@MainActor (AccountReadings, AccountAskings) -> Void)?

    /// Each account's readings as last read from the store, bounded as `Recorder.recentReadings` bounds them.
    private var readings: AccountReadings
    /// Each account's newest asking, as the store held it when it was opened and as each recorded
    /// asking left it.
    private var askings: AccountAskings
    /// What each account has dropped since the store was opened. A write that began before a drop and ends
    /// after it does not put back what the drop took away.
    private var dropped: [AccountID: Dropped] = [:]
    private var chain: Task<Void, Never> = Task {}
    private var beat: Task<Void, Never>?

    /// How often the app tells the store it is watching, and the silence after which a beat opens a new
    /// span. A beat a minute marks a span to the minute, as the polls are spaced, for one small write a
    /// minute. The gap allows two beats lost to a busy or coalesced timer before it calls the silence a
    /// sleep, a crash or a quit.
    static let beatInterval: Duration = .seconds(60)
    static let beatGap: TimeInterval = 150

    /// Opens the record on a store, reading once what the app shows before its first poll: each
    /// account's recent readings and its newest asking.
    public static func open(_ recorder: Recorder, now: @escaping @Sendable () -> Date, log: Logger) async throws -> UsageRecord {
        let recent = try await recorder.recentReadings()
        let askings = try await recorder.newestAskings()
        return UsageRecord(recorder: recorder, now: now, log: log, readings: Self.keyed(recent), askings: Self.keyed(askings))
    }

    private init(recorder: Recorder, now: @escaping @Sendable () -> Date, log: Logger, readings: AccountReadings, askings: AccountAskings) {
        self.recorder = recorder
        self.now = now
        self.log = log
        self.readings = readings
        self.askings = askings
    }

    /// Publishes each account's readings and newest asking as the store held them when it was
    /// opened. Call once, at start, so the panel has the last numbers, the week, and the reason of an
    /// asking that failed, before the first poll lands. Each reading carries the time it was true at.
    public func restoreReadings() {
        onPublish?(readings, askings)
    }

    /// Records an account's asking, with the provider's answer, and publishes it as the account's
    /// newest asking, with the account's readings read back from the store when the asking added one.
    func record(_ id: AccountID, _ kept: Asking, answer: Data?) {
        let before = dropped[id, default: Dropped()]
        chain { recorder in
            try await recorder.record(kept, answer: answer)
            guard case .reading = kept.outcome else { return nil }
            return try await recorder.recentReadings(of: kept.account)
        } then: { record, recent in
            record.take(id, kept, recent, since: before)
        } otherwise: { record in
            // The store did not keep the asking, and the poll still came: the card says it, so its rows
            // never stand as current on a reading older than the one in hand.
            let recent: [SentReading]? = if case .reading(let sent) = kept.outcome { (record.readings[id] ?? []) + [sent] } else { nil }
            record.take(id, kept, recent, since: before)
        }
    }

    /// Takes in what a write brought, the asking and the readings when it changed them, but for what the account
    /// has dropped since the write was made.
    private func take(_ id: AccountID, _ kept: Asking, _ recent: [SentReading]?, since before: Dropped) {
        let now = dropped[id, default: Dropped()]
        guard now.histories == before.histories else { return }
        if now.signIns == before.signIns { askings[id] = kept }
        if let recent { readings[id] = recent }
    }

    /// How often an account's history was forgotten, and how often its sign-in was replaced.
    private struct Dropped {
        var histories = 0, signIns = 0
    }

    /// Drops the account's newest asking, once a person has signed it in again: it says how the sign-in before
    /// this one ended. The readings stay, and so does the asking in the store.
    func signedInAgain(_ id: AccountID) {
        dropped[id, default: Dropped()].signIns += 1
        askings[id] = nil
        onPublish?(readings, askings)
    }

    /// Keeps what a post of the Room spent and the runs it says, outside the chain and off the main actor: the hub's host
    /// calls it in a task of its own for each post, and two posts kept in either order leave the same rows. A write that
    /// fails, as after `close()`, is logged and costs that post's dollars and runs alone.
    public nonisolated func keep(_ spent: Spent) async {
        do {
            try await recorder.add(spent)
        } catch {
            log.error("The store did not keep what a post spent: \(String(describing: error), privacy: .public)")
        }
    }

    /// Answers a request for an estimate from the store, off the main actor, and keeps what comes of it. The hub's host calls it for each one. What the
    /// person hid is read from his preferences, which `HiddenAccounts` holds for `qota` too.
    public nonisolated func estimate(_ ask: EstimateAsk, from asker: AskingLoop?, hiding hidden: Set<AccountID> = HiddenAccounts.ids(in: .standard)) async -> EstimateAnswer {
        await recorder.answer(ask, from: asker, hiding: hidden, TimeWords(locale: .current, timeZone: .current, now: now())) { [log] error in
            log.error("The store did not take or give what an estimate needs: \(String(describing: error), privacy: .public)")
        }
    }

    /// Removes an account's history, its readings, its askings and their answers: from what is published at
    /// the call, whether or not the store then keeps the forgetting, and from the store in the chain. It takes
    /// its place there at the call, so every asking recorded after the call goes in after the forgetting, and it
    /// waits for `after` before it deletes. `then` runs once the forgetting is kept, and never when the write fails.
    public func forget(_ id: AccountID, after: (@MainActor @Sendable () async -> Void)? = nil,
                       then: (@MainActor () -> Void)? = nil) {
        drop(id)
        chain { recorder in
            await after?()
            try await recorder.forget(id)
            return nil
        } then: { _, _ in
            then?()
        }
    }

    /// Takes an account's readings and newest asking out of what is published, and lets no write already made bring them
    /// back. For an account that was removed: `RemovedAccounts` deletes its history from the store.
    func drop(_ id: AccountID) {
        dropped[id, default: Dropped()].histories += 1
        (readings[id], askings[id]) = (nil, nil)
        onPublish?(readings, askings)
    }

    /// Beats while the app runs, from now until `stopWatching()`. A beat after a sleep finds the span
    /// ended at the sleep and opens a new one.
    public func startWatching() {
        guard beat == nil else { return }
        let (recorder, now, log) = (recorder, now, log)
        beat = Task {
            while !Task.isCancelled {
                do {
                    try await recorder.beat(at: now(), gap: Self.beatGap)
                } catch {
                    log.error("The store did not take a beat: \(String(describing: error), privacy: .public)")
                }
                try? await Task.sleep(for: Self.beatInterval, tolerance: .seconds(10))
            }
        }
    }

    public func stopWatching() {
        beat?.cancel()
        beat = nil
    }

    /// Waits for every write made so far, stops the beat, and closes the store, so its files can be
    /// removed. Nothing is recorded after it. The delete of a long history can run for seconds, and the close waits for it,
    /// off the main actor, so that a quit that waits no longer than its limit can go on.
    public func close() async {
        stopWatching()
        await settled()
        do {
            try await Self.close(recorder)
        } catch {
            log.error("The store did not close: \(String(describing: error), privacy: .public)")
        }
    }

    @concurrent
    private nonisolated static func close(_ recorder: Recorder) async throws {
        try recorder.close()
    }

    /// Waits for every write made so far, and what each ran once it was kept.
    func settled() async {
        await chain.value
    }

    /// Runs one write after every write before it, then hands what it read back over on the main
    /// actor and publishes. A write that fails is logged, and publishes only what `otherwise` says.
    private func chain(_ write: @escaping @Sendable (Recorder) async throws -> [SentReading]?,
                       then: @escaping @MainActor (UsageRecord, [SentReading]?) -> Void,
                       otherwise: (@MainActor (UsageRecord) -> Void)? = nil) {
        let (previous, recorder, log) = (chain, recorder, log)
        chain = Task { [weak self] in
            await previous.value
            do {
                let recent = try await write(recorder)
                guard let self else { return }
                then(self, recent)
                self.onPublish?(self.readings, self.askings)
            } catch {
                log.error("The store did not take a write: \(String(describing: error), privacy: .public)")
                guard let self, let otherwise else { return }
                otherwise(self)
                self.onPublish?(self.readings, self.askings)
            }
        }
    }

    /// Each account's readings, keyed by the account.
    private static func keyed(_ accounts: [[SentReading]]) -> AccountReadings {
        Dictionary(accounts.compactMap { readings in readings.first.map { ($0.account, readings) } }, uniquingKeysWith: { _, later in later })
    }

    private static func keyed(_ askings: [Asking]) -> AccountAskings {
        Dictionary(askings.map { ($0.account, $0) }, uniquingKeysWith: { _, later in later })
    }
}
