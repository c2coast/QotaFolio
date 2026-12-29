import Foundation
import Kit
import QotaFolioCore
import Store
import Testing

/// A poll's reading as the Engine reads it, and a poll's failure in Kit's words and in the store. Each
/// expected value is worked by hand.
@Suite("A poll in the store")
struct MappingTests {
    let id = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!)
    let kit = Kit.AccountID("00000000-0000-4000-8000-00000000000A")
    let t = Date(timeIntervalSince1970: 1_764_000_000)

    /// A poll of every shape of limit a provider sends: the session, the week, Fable's week spent and a
    /// month with no reset.
    var sent: SentReading {
        SentReading(
            account: kit, at: t,
            limits: [
                .init(kind: Limit.Kind(model: nil, period: .session), used: 37.25, resets: t + 4 * 3600 + 17),
                .init(kind: .week, used: 81.5, resets: t + 3 * 86400 + 1, severity: .warning),
                .init(kind: .modelWeek("Fable"), used: 100, resets: t + 2 * 86400, severity: .critical),
                .init(kind: Limit.Kind(model: nil, period: .other(seconds: 30 * 86400)), used: 4, resets: nil, severity: .normal),
            ])
    }

    @Test("The Engine reads a sent reading in hundredths and to the minute")
    func hundredthsAndMinutes() {
        // 1_764_000_000 is on a minute, so a reset 17 seconds past one, or one second past, is that minute.
        let limits = sent.reading.limits
        let resets: [Date?] = [t + 4 * 3600, t + 3 * 86400, t + 2 * 86400, nil]
        #expect(limits.map(\.used.value) == [37.25, 81.5, 100, 4])
        #expect(limits.map { $0.resets?.instant } == resets)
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
            (.manual, "manual"), (.accountAdded, "accountAdded"),
        ]
        #expect(triggers.map { Asking.Trigger($0.0).rawValue } == triggers.map(\.1))
    }
}
