import Foundation
import Kit
@testable import QotaFolioKit
import QotaFolioModel
import Store
import Testing

/// A poll's reading as the Engine reads it, and how a poll ended in Kit's words and in the store. Each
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

    /// Two ends have no line, because each stops a Debug build where it stands: a 401 that took no refresh, and a vault
    /// that is storing a sign-in.
    @Test("Each way an asking ends is one outcome the store keeps, and an account removed while it was asked keeps none")
    func eachEnd() {
        let revision = CredentialRevision(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000B1")!)
        let ends: [(FlightOutcome, Asking.Outcome?)] = [
            (.success(reading: sent, attemptedAt: t), .reading(sent)),
            (.providerFailure(error: .rateLimited(retryAfter: .seconds(600)), attemptedAt: t), .noReading(.rateLimited)),
            (.providerFailure(error: .rateLimited(retryAfter: nil), attemptedAt: t), .noReading(.rateLimited)),
            (.providerFailure(error: .temporarilyUnavailable, attemptedAt: t), .noReading(.unavailable)),
            (.providerFailure(error: .invalidPayload, attemptedAt: t), .noReading(.unreadableAnswer)),
            (.providerFailure(error: .configuration, attemptedAt: t), .noReading(.misconfigured)),
            (.vaultFailure(error: .temporarilyUnavailable, attemptedAt: nil), .noReading(.unavailable)),
            (.vaultFailure(error: .storageTemporarilyUnavailable, attemptedAt: nil), .noReading(.keychainUnavailable)),
            (.vaultFailure(error: .credentialUnavailable, attemptedAt: nil), .noReading(.misconfigured)),
            (.vaultFailure(error: .credentialCorrupt, attemptedAt: nil), .noReading(.signInUnreadable)),
            (.vaultFailure(error: .providerMismatch, attemptedAt: nil), .noReading(.misconfigured)),
            (.vaultFailure(error: .reauthenticationRequired(failedRevision: revision), attemptedAt: t), .noReading(.needsSignIn)),
            (.vaultFailure(error: .accountRemoved, attemptedAt: nil), nil),
            (.authorizationRejected(revision: revision, attemptedAt: t), .noReading(.signInRefused)),
            (.temporaryFailure(attemptedAt: nil), .noReading(.unavailable)),
        ]
        for (end, outcome) in ends {
            #expect(Ending(end).outcome == outcome, "\(end)")
        }
    }

    @Test("A failed poll is an asking with no reading and no number")
    func aFailedPoll() async throws {
        let outcome = try #require(Ending(.providerFailure(error: .invalidPayload, attemptedAt: t)).outcome)
        let asking = Asking(account: Kit.AccountID(id), at: t, trigger: .init(PollTrigger.manual), took: .milliseconds(850), outcome: outcome)
        #expect(asking == Asking(account: kit, at: t, trigger: .manual, took: .milliseconds(850), outcome: .noReading(.unreadableAnswer)))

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
