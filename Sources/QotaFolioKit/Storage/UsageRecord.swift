import Foundation
import Kit
import OSLog
import QotaFolioCore

/// Each account's readings, as Kit reads them, in time order, the newest poll last. Keyed by the
/// app's account.
public typealias AccountReadings = [QotaFolioModel.AccountID: [Reading]]

/// The polling store's side of the Recorder: every settled poll goes in as an asking, each account's
/// readings come back out of the store, and the store hears that the app is watching.
///
/// Every call returns at once. The writes are chained in the order they were made, so an account's
/// readings are read back after its own asking went in and after any earlier removal, and the
/// Recorder runs each on its own queue. A write that fails is logged and costs that one asking: the
/// card already shows the poll, and the next asking is recorded as if nothing happened.
@MainActor
public final class UsageRecord {
    private let recorder: Recorder
    private let now: @Sendable () -> Date
    private let log: Logger

    /// Where each account's readings go. `AccountsStore` sets this and publishes what arrives.
    public var onReadings: (@MainActor (AccountReadings) -> Void)?

    /// Each account's readings as last read from the store, bounded as `Recorder.recentReadings` bounds them.
    private var readings: AccountReadings
    /// Each account's newest reading when the store was opened: the card's face before the first poll.
    private let newest: [QotaFolioModel.AccountID: SentReading]
    private var chain: Task<Void, Never> = Task {}
    private var beat: Task<Void, Never>?

    /// How often the app tells the store it is watching, and the silence after which a beat opens a new
    /// span. A beat a minute marks a span to the minute, as the polls are spaced, for one small write a
    /// minute. The gap allows two beats lost to a busy or coalesced timer before it calls the silence a
    /// sleep, a crash or a quit.
    static let beatInterval: Duration = .seconds(60)
    static let beatGap: TimeInterval = 150

    /// Opens the record on a store, reading once what the app shows before its first poll: each
    /// account's newest reading and its recent readings.
    public static func open(_ recorder: Recorder, now: @escaping @Sendable () -> Date, log: Logger) async throws -> UsageRecord {
        let newest = try await recorder.newestReadings()
        let recent = try await recorder.recentReadings()
        return UsageRecord(recorder: recorder, now: now, log: log, newest: Self.keyed(newest.map { [$0] }), readings: Self.keyed(recent))
    }

    private init(recorder: Recorder, now: @escaping @Sendable () -> Date, log: Logger,
                 newest: [QotaFolioModel.AccountID: [SentReading]], readings: [QotaFolioModel.AccountID: [SentReading]]) {
        self.recorder = recorder
        self.now = now
        self.log = log
        self.newest = newest.compactMapValues(\.last)
        self.readings = readings.mapValues { $0.map(\.reading) }
    }

    /// The newest reading of each account the store holds, as the snapshot it was sent as. Call once, at
    /// start, before the first poll. Each carries the time it was true at, so the card ages it.
    public func restoreSnapshots(providers: [QotaFolioModel.AccountID: AccountProvider]) -> [QotaFolioModel.AccountID: UsageSnapshot] {
        newest.reduce(into: [:]) { snapshots, entry in
            guard let provider = providers[entry.key] else { return }
            snapshots[entry.key] = UsageSnapshot(entry.value, provider: provider)
        }
    }

    /// Publishes each account's readings as the store held them when it was opened. Call once, at
    /// start, so the panel has the week before the first poll lands.
    public func restoreReadings() {
        onReadings?(readings)
    }

    /// Records one settled poll as an asking, with the provider's answer whole, and publishes the
    /// account's readings read back from the store when the asking added one.
    func record(_ asking: PollAsking, of id: QotaFolioModel.AccountID, snapshot: UsageSnapshot?, phase: AccountPollPhase) {
        guard let kept = Asking(account: id, at: asking.at, trigger: asking.trigger, took: asking.took, snapshot: snapshot, phase: phase) else {
            return
        }
        let answer = asking.answer
        chain { recorder in
            try await recorder.record(kept, answer: answer)
            guard case .reading = kept.outcome else { return nil }
            return try await recorder.recentReadings(of: kept.account)
        } then: { record, recent in
            record.readings[id] = recent.map(\.reading)
        }
    }

    /// Removes an account's history from the store, its readings, its askings and its answers, and
    /// from what is published.
    public func forget(_ id: QotaFolioModel.AccountID) {
        chain { recorder in
            try await recorder.forget(Kit.AccountID(id))
            return []
        } then: { record, _ in
            record.readings[id] = nil
        }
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
    /// removed. Nothing is recorded after it.
    public func close() async {
        stopWatching()
        await chain.value
        do {
            try recorder.close()
        } catch {
            log.error("The store did not close: \(String(describing: error), privacy: .public)")
        }
    }

    /// Runs one write after every write before it, then, when it read an account's readings back,
    /// hands them over on the main actor and publishes.
    private func chain(_ write: @escaping @Sendable (Recorder) async throws -> [SentReading]?,
                       then: @escaping @MainActor (UsageRecord, [SentReading]) -> Void) {
        let (previous, recorder, log) = (chain, recorder, log)
        chain = Task { [weak self] in
            await previous.value
            do {
                guard let recent = try await write(recorder), let self else { return }
                then(self, recent)
                self.onReadings?(self.readings)
            } catch {
                log.error("The store did not take a write: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Each account's readings keyed by the app's account. An account whose id is no UUID is no
    /// account of this app.
    private static func keyed(_ accounts: [[SentReading]]) -> [QotaFolioModel.AccountID: [SentReading]] {
        Dictionary(accounts.compactMap { readings in
            readings.first.flatMap { QotaFolioModel.AccountID($0.account) }.map { ($0, readings) }
        }, uniquingKeysWith: { _, later in later })
    }
}
