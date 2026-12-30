import Foundation
import Kit
@testable import QotaFolioKit
import Synchronization
import Testing

// What stands in for the world of a sign-in on `SignInBench`: a Keychain that is slow to answer, a provider that answers when
// the test says, the sign-ins as the test writes them, and the clock of a provider's wait.

/// The Keychain that has kept a sign-in and not yet said so. A held write is in the store, and its call returns once the test
/// lets it go. It blocks the vault's own thread, as a slow Keychain does.
final class HeldWrites: CredentialItemStore {
    private let base: InMemoryItemStore
    private let state = Mutex<(holds: Bool, held: DispatchSemaphore?)>((false, nil))

    init(_ base: InMemoryItemStore) { self.base = base }

    /// True while a write is in the store and its call has not returned.
    var isHolding: Bool { state.withLock { $0.held != nil } }

    /// Holds the next write.
    func hold() { state.withLock { $0.holds = true } }

    func letGo() {
        state.withLock { state in
            state.held?.signal()
            state = (false, nil)
        }
    }

    func upsert(_ data: Data, for reference: CredentialReference) throws {
        try base.upsert(data, for: reference)
        let held = state.withLock { state -> DispatchSemaphore? in
            state.held = state.holds ? DispatchSemaphore(value: 0) : nil
            return state.held
        }
        held?.wait()
    }

    func read(_ reference: CredentialReference) throws -> Data? { try base.read(reference) }
    func delete(_ reference: CredentialReference) throws { try base.delete(reference) }
    func deleteAllOwnedItems() throws { try base.deleteAllOwnedItems() }
    func enumerateReferences() throws -> Set<CredentialReference> { try base.enumerateReferences() }
}

/// The vault at a standstill, on its own thread. See `SignInBench.stopTheVault`.
final class VaultStop: Sendable {
    let isStanding = Mutex(false)
    private let gate = DispatchSemaphore(value: 0)

    fileprivate func stand() {
        isStanding.withLock { $0 = true }
        gate.wait()
    }

    func letGo() { gate.signal() }
}

extension QotaFolioTokenVault {
    func stand(at stop: VaultStop) { stop.stand() }
}

/// The provider, asked whose account a sign-in is. Each question waits until the test answers it, or until the app gives
/// it up, as a request ends when its task is cancelled.
final class AskedProvider: ProviderIdentityFetching {
    struct CouldNotSay: Error {}

    let provider: Provider = .anthropic
    private let questions = Mutex<[(token: String, answers: AsyncStream<Account.ProviderIdentity?>.Continuation)]>([])

    var asked: Int { questions.withLock { $0.count } }

    /// The access token of each sign-in it was asked about, in the order the questions came.
    var askedAbout: [String] { questions.withLock { $0.map(\.token) } }

    /// Answers a question, counted from 0 in the order they came. An answer of nil is a provider that could not say.
    func answer(_ identity: Account.ProviderIdentity?, question: Int = 0) {
        let question = questions.withLock { $0[question].answers }
        question.yield(identity)
        question.finish()
    }

    func fetchIdentity(token: ValidAccessToken) async throws -> Account.ProviderIdentity {
        let (answers, question) = AsyncStream.makeStream(of: Account.ProviderIdentity?.self)
        let token = Bench.text(token.accessToken)
        questions.withLock { $0.append((token, question)) }
        for await answer in answers {
            guard let answer else { throw CouldNotSay() }
            return answer
        }
        throw CancellationError()
    }
}

/// One attempt's sign-in as the test writes it. It reports its phases, waits until the test lets it go when it is told to
/// wait, and then hands over a grant or fails. It does not notice a cancellation: a provider's answer that is already on
/// its way does not either.
///
/// It can report phases once more after it is let go, as an attempt does that has not yet heard that it was cancelled. It
/// calls `onReport` after each report in the same step on the main actor, so a test reads there what the report left.
final class ScriptedSignIn: OAuthTokenAcquirer {
    let provider: Provider
    private let phases: [AccountFlowPhase]
    private let late: [AccountFlowPhase]
    private let onReport: @MainActor @Sendable () -> Void
    private let ends: Result<OAuthTokenSet, OAuthLoginError>
    private let gate: Mutex<(isOpen: Bool, waiting: CheckedContinuation<Void, Never>?)>
    private let hasEnded = Mutex(false)

    private init(provider: Provider = .anthropic, phases: [AccountFlowPhase], waits: Bool, late: [AccountFlowPhase] = [],
                 onReport: @escaping @MainActor @Sendable () -> Void = {}, ends: Result<OAuthTokenSet, OAuthLoginError>) {
        (self.provider, self.phases, self.late, self.onReport, self.ends) = (provider, phases, late, onReport, ends)
        gate = Mutex((!waits, nil))
    }

    /// A sign-in that hands over the grant of `name`, whose tokens are `access-<name>` and `refresh-<name>`.
    static func granting(_ name: String, from provider: Provider = .anthropic, phases: [AccountFlowPhase] = [.exchanging], waits: Bool = false, late: [AccountFlowPhase] = [],
                         onReport: @escaping @MainActor @Sendable () -> Void = {}) -> ScriptedSignIn {
        ScriptedSignIn(provider: provider, phases: phases, waits: waits, late: late, onReport: onReport, ends: .success(OAuthTokenSet(
            provider: provider, accessToken: SecretString("access-\(name)"), refreshToken: SecretString("refresh-\(name)"),
            expiresAt: Polls.moment + 28_800, account: provider == .openai ? SecretString("acct-\(name)") : nil)))
    }

    static func failing(_ error: OAuthLoginError) -> ScriptedSignIn {
        ScriptedSignIn(phases: [], waits: false, ends: .failure(error))
    }

    /// The refresh token of the grant, once it has handed it over.
    var granted: String? {
        hasEnded.withLock { $0 } ? try? Bench.text(ends.get().refreshToken) : nil
    }

    func letGo() {
        let waiting = gate.withLock { gate in
            gate.isOpen = true
            defer { gate.waiting = nil }
            return gate.waiting
        }
        waiting?.resume()
    }

    func acquireTokens(report: @MainActor @Sendable @escaping (AccountFlowPhase) -> Void) async throws -> OAuthTokenSet {
        for phase in phases { await say(phase, to: report) }
        await withCheckedContinuation { waiting in
            let isOpen = gate.withLock { gate in
                if !gate.isOpen { gate.waiting = waiting }
                return gate.isOpen
            }
            if isOpen { waiting.resume() }
        }
        for phase in late { await say(phase, to: report) }
        hasEnded.withLock { $0 = true }
        return try ends.get()
    }

    @MainActor private func say(_ phase: AccountFlowPhase, to report: @MainActor @Sendable (AccountFlowPhase) -> Void) {
        report(phase)
        onReport()
    }
}

/// The sign-ins the coordinator gets, one for each attempt, in the order the test wrote them. An attempt that the test did
/// not write fails the test.
final class ScriptedSignIns: Sendable {
    private let coming = Mutex<[ScriptedSignIn]>([])

    func append(_ signIn: ScriptedSignIn) {
        coming.withLock { $0.append(signIn) }
    }

    func next() -> ScriptedSignIn {
        let signIn = coming.withLock { $0.isEmpty ? nil : $0.removeFirst() }
        guard let signIn else {
            Issue.record("An attempt began that the test did not write.")
            return .failing(.exchangeFailed)
        }
        return signIn
    }
}

/// The monotonic clock, which stands where the test moves it.
final class MovedClock: MonotonicClock {
    private let instant = Mutex(ContinuousClock.now)

    var now: ContinuousClock.Instant { instant.withLock { $0 } }

    func advance(by duration: Duration) {
        instant.withLock { $0 += duration }
    }

    /// The coordinator reads the clock and never sleeps on it.
    func sleep(until deadline: ContinuousClock.Instant) async throws {
        Issue.record("The coordinator slept on the bench's clock, which does not wake a sleeper.")
        throw CancellationError()
    }
}
