import Synchronization

// A wait with a deadline, for work that may not end in time or at all. The quit and Uninstall wait with it, and so does a
// sign-in while its provider is asked whose account it is.

nonisolated enum TerminationWaitResult<Value: Sendable>: Sendable {
    case completed(Value)
    case expired
}

/// Resolves once. The first of the two racers wins and every later resolution is dropped,
/// so a wait can never be lost between the racer starting and the caller suspending.
nonisolated final class TerminationWaitLatch<Value: Sendable>: Sendable {
    private struct State {
        var result: TerminationWaitResult<Value>?
        var continuation: CheckedContinuation<TerminationWaitResult<Value>, Never>?
    }

    private let state = Mutex(State())

    func wait() async -> TerminationWaitResult<Value> {
        await withCheckedContinuation { continuation in
            let immediate = state.withLock { state -> TerminationWaitResult<Value>? in
                if let result = state.result {
                    return result
                }
                state.continuation = continuation
                return nil
            }
            if let immediate {
                continuation.resume(returning: immediate)
            }
        }
    }

    func resolve(_ result: TerminationWaitResult<Value>) {
        let continuation = state.withLock { state -> CheckedContinuation<TerminationWaitResult<Value>, Never>? in
            guard state.result == nil else { return nil }
            state.result = result
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.resume(returning: result)
    }
}

/// Waits at most `timeout` for `work`, and returns nil when the deadline wins.
///
/// The work keeps running after the deadline; only the caller stops waiting. A structured
/// timeout cannot do that: a task group does not leave its scope until every child returns,
/// so one cancellation-resistant Keychain or browser task would hold the group — and, above
/// it, AppKit's `terminateLater` — open forever. Cancellation is a request, never a
/// guarantee, so every shutdown wait needs a deadline that does not depend on it.
public nonisolated func awaitWithinTerminationDeadline<Value: Sendable>(
    _ timeout: Duration,
    _ work: @escaping @Sendable () async -> Value
) async -> Value? {
    let latch = TerminationWaitLatch<Value>()
    Task { @concurrent in
        latch.resolve(.completed(await work()))
    }
    let deadline = Task { @concurrent in
        try? await ContinuousClock().sleep(for: timeout)
        latch.resolve(.expired)
    }
    defer { deadline.cancel() }

    switch await latch.wait() {
    case .completed(let value):
        return value
    case .expired:
        return nil
    }
}
