import Foundation
import Kit
import QotaFolioCore
import Store
import Testing

/// A poll's reading through the store and back to the old tree's snapshot, and its failure in Kit's
/// words. Each expected value is worked by hand from the poll below.
@Suite("A poll in the store")
struct MappingTests {
    let id = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!)
    let kit = Kit.AccountID("00000000-0000-4000-8000-00000000000A")
    let t = Date(timeIntervalSince1970: 1_764_000_000)

    /// A poll of every shape a provider sends: the session, the week at a warning, Fable's week spent,
    /// a month with no reset, the plan, the extra usage and the credits.
    var sent: SentReading {
        SentReading(
            account: kit, at: t,
            limits: [
                .init(kind: Limit.Kind(model: nil, period: .session), used: 37.25, resets: t + 4 * 3600 + 17),
                .init(kind: .week, used: 81.5, resets: t + 3 * 86400 + 1, severity: .warning),
                .init(kind: .modelWeek("Fable"), used: 100, resets: t + 2 * 86400, severity: .critical),
                .init(kind: Limit.Kind(model: nil, period: .other(seconds: 30 * 86400)), used: 4, resets: nil, severity: .normal),
            ],
            plan: "Max 20x", extraUsage: .init(isEnabled: true, monthlyLimit: 50, usedCredits: 12.5, utilization: 25, currency: "USD"),
            credits: .init(count: 7, dollars: 0.7))
    }

    /// The same poll as the old tree's card reads it.
    var poll: UsageSnapshot {
        UsageSnapshot(
            provider: .anthropic,
            readings: [
                UsageReading(scope: nil, period: .session, window: UsageWindow(usedPercent: 37.25, resetsAt: t + 4 * 3600 + 17, severity: nil)),
                UsageReading(scope: nil, period: .weekly, window: UsageWindow(usedPercent: 81.5, resetsAt: t + 3 * 86400 + 1, severity: .warning)),
                UsageReading(scope: "Fable", period: .weekly, window: UsageWindow(usedPercent: 100, resetsAt: t + 2 * 86400, severity: .critical)),
                UsageReading(scope: nil, period: .other(seconds: 30 * 86400), window: UsageWindow(usedPercent: 4, resetsAt: nil, severity: .normal)),
            ],
            planName: "Max 20x",
            extraUsage: ExtraUsage(isEnabled: true, monthlyLimit: 50, usedCredits: 12.5, utilization: 25, currency: "USD"),
            credits: UsageCredits(count: 7, dollars: 0.7),
            fetchedAt: t)
    }

    @Test("The Engine reads a sent reading in hundredths and to the minute")
    func hundredthsAndMinutes() {
        // 1_764_000_000 is on a minute, so a reset 17 seconds past one, or one second past, is that minute.
        let limits = sent.reading.limits
        let resets: [Date?] = [t + 4 * 3600, t + 3 * 86400, t + 2 * 86400, nil]
        #expect(limits.map(\.used.value) == [37.25, 81.5, 100, 4])
        #expect(limits.map { $0.resets?.instant } == resets)
    }

    @Test("A reading goes into the store as an asking and comes back to the card's snapshot whole")
    func throughTheStore() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        let asking = try #require(Asking(account: id, at: t - 2, trigger: .scheduled, took: .milliseconds(1400), reading: sent, phase: .current))
        try await recorder.record(asking, answer: Data(#"{"five_hour":{}}"#.utf8))

        let newest = try #require(try await recorder.newestReadings().first)
        #expect(UsageSnapshot(newest, provider: .anthropic) == poll)
        #expect(try await recorder.askings(of: kit).map(\.trigger) == [.scheduled])
    }

    @Test("A labelled limit goes back to the old tree's snapshot under its label, beside the week it never takes")
    func aLabelledLimit() {
        let sent = SentReading(account: kit, at: t, limits: [
            .init(kind: .week, used: 81.5, resets: t + 3 * 86400 + 1),
            .init(kind: Limit.Kind(label: "Spark", period: .week), used: 12, resets: t + 86400, severity: .warning),
        ])
        let snapshot = UsageSnapshot(sent, provider: .openai)
        #expect(snapshot.readings == [
            UsageReading(scope: nil, period: .weekly, window: UsageWindow(usedPercent: 81.5, resetsAt: t + 3 * 86400 + 1, severity: nil)),
            UsageReading(scope: "Spark", period: .weekly, window: UsageWindow(usedPercent: 12, resetsAt: t + 86400, severity: .warning)),
        ])
        #expect(snapshot.weekly?.usedPercent == 81.5)
    }

    @Test("Each reason a poll fails for is one reason for no reading, and a poll that did not fail has none")
    func eachFailure() {
        let phases: [(AccountPollPhase, NoReading?)] = [
            (.stale(.rateLimited(retryAt: t)), .rateLimited),
            (.stale(.rateLimited(retryAt: nil)), .rateLimited),
            (.stale(.temporarilyUnavailable), .unavailable),
            (.stale(.invalidPayload), .unreadableAnswer),
            (.stale(.authorizationRejectedAfterRefresh), .signInRefused),
            (.stale(.storageTemporarilyUnavailable), .keychainUnavailable),
            (.stale(.credentialUnreadable), .signInUnreadable),
            (.configurationFailure, .misconfigured),
            (.suspendedForReauthentication, .needsSignIn),
            (.current, nil),
            (.waitingForFirstSnapshot, nil),
        ]
        for (phase, reason) in phases {
            #expect(NoReading(phase) == reason, "\(phase)")
        }
    }

    @Test("A failed poll is an asking with no reading and no number")
    func aFailedPoll() async throws {
        let asking = try #require(Asking(account: id, at: t, trigger: .manual, took: .milliseconds(850), reading: nil, phase: .stale(.invalidPayload)))
        #expect(asking == Asking(account: kit, at: t, trigger: .manual, took: .milliseconds(850), outcome: .noReading(.unreadableAnswer)))
        #expect(Asking(account: id, at: t, trigger: .manual, took: .zero, reading: nil, phase: .current) == nil)

        let recorder = try Recorder(file: try LegacyFolder().store)
        try await recorder.record(asking, answer: Data("<html>".utf8))
        #expect(try await recorder.askings(of: kit) == [asking])
        #expect(try await recorder.readings().isEmpty)
    }

    @Test("Each trigger is the word the store keeps")
    func eachTrigger() {
        let triggers: [(PollTrigger, String)] = [
            (.scheduled, "scheduled"), (.work, "scheduled"), (.panelOpened, "panelOpened"), (.wake, "wake"), (.networkRestored, "networkRestored"),
            (.manual, "manual"), (.accountAdded, "accountAdded"), (.contextChanged, "contextChanged"),
        ]
        #expect(triggers.map { Asking.Trigger($0.0).rawValue } == triggers.map(\.1))
    }
}
