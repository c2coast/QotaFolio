import Foundation
import Kit

private nonisolated enum OpenAIRaceResult<Value: Sendable>: Sendable {
    case operation(Value)
    case deadline
}

nonisolated struct OpenAIPollIteration: Sendable {
    let step: OpenAIDeviceCodeClient.PollStep
    let completedAt: ContinuousClock.Instant
}

public nonisolated struct OpenAIOAuthAcquirer: OAuthTokenAcquirer {
    public let provider: Provider = .openai

    private let transport: any HTTPTransport
    private let browser: any BrowserOpening
    private let clock: any MonotonicClock
    private let now: @Sendable () -> Date
    private let log: any RedactingLog

    public init(
        transport: any HTTPTransport,
        browser: any BrowserOpening,
        clock: any MonotonicClock,
        now: @escaping @Sendable () -> Date,
        log: any RedactingLog
    ) {
        self.transport = transport
        self.browser = browser
        self.clock = clock
        self.now = now
        self.log = log
    }

    public func acquireTokens(
        report: @MainActor @Sendable @escaping (AccountFlowPhase) -> Void
    ) async throws -> OAuthTokenSet {
        let client = OpenAIDeviceCodeClient(
            transport: transport,
            clock: clock,
            now: now,
            log: log
        )
        let start = try await client.usercode()
        let issuedAt = clock.now
        let receivedAt = now()
        // The server states its own expiry, so the client honours it instead of running a
        // second, private fifteen-minute timer beside it. Two clocks for one deadline agree
        // only by luck. `OpenAIWire.deviceDeadline` is the bound when the server said no time to come.
        let remaining = start.expiresAt.map { $0.timeIntervalSince(receivedAt) }
        let lifetime: Duration = if let remaining, remaining.isFinite, remaining > 0 {
            .seconds(remaining)
        } else {
            OpenAIWire.deviceDeadline
        }
        let deadline = issuedAt.advanced(by: lifetime)
        let displayExpiresAt = start.expiresAt ?? receivedAt.addingTimeInterval(
            Double(OpenAIWire.deviceDeadline.components.seconds)
        )
        guard let verificationURL = URL(string: OpenAIWire.verificationURL) else {
            throw OAuthLoginError.startFailed(.transport)
        }

        await report(
            .awaitingDeviceCode(
                userCode: start.userCode,
                verificationURL: verificationURL,
                expiresAt: displayExpiresAt
            )
        )
        try Task.checkCancellation()

        let browserResult = try await raceAgainstDeadline(deadline: deadline) {
            await browser.open(verificationURL)
        }
        switch browserResult {
        case .operation:
            break
        case .deadline:
            throw OAuthLoginError.deadlineExpired
        }

        var pollInterval = start.interval
        var nextPollStart = issuedAt.advanced(by: pollInterval)

        while true {
            try Task.checkCancellation()
            let scheduledStart = nextPollStart
            let iteration = try await raceAgainstDeadline(deadline: deadline) {
                try await clock.sleep(until: scheduledStart)
                try Task.checkCancellation()
                let step = try await client.poll(start)
                return OpenAIPollIteration(step: step, completedAt: clock.now)
            }

            switch iteration {
            case .deadline:
                guard case .authorized(let payload) = try await asksOnceMore(client, start) else {
                    throw OAuthLoginError.deadlineExpired
                }
                return try await finish(payload, with: client, report: report)

            case .operation(let completed):
                switch completed.step {
                case .pending:
                    nextPollStart = completed.completedAt.advanced(by: pollInterval)

                case .slowDown:
                    pollInterval += OpenAIWire.slowDownWidening
                    nextPollStart = completed.completedAt.advanced(by: pollInterval)

                case .authorized(let payload):
                    return try await finish(payload, with: client, report: report)
                }
            }
        }
    }

    /// The time is up. He may have approved since the last asking, so ChatGPT is asked once more, and not for long: the step
    /// says already that the code has expired. An asking that fails now says no more than that.
    private func asksOnceMore(_ client: OpenAIDeviceCodeClient, _ start: OpenAIDeviceCodeClient.Start) async throws -> OpenAIDeviceCodeClient.PollStep? {
        let answer = try? await raceAgainstDeadline(deadline: clock.now.advanced(by: OpenAIWire.lastAsking)) {
            try await client.poll(start)
        }
        try Task.checkCancellation()
        guard case .operation(let step) = answer else { return nil }
        return step
    }

    /// He approved. The step says so before anything can fail.
    private func finish(_ payload: OpenAIDevicePollDTO?, with client: OpenAIDeviceCodeClient,
                        report: @MainActor @Sendable (AccountFlowPhase) -> Void) async throws -> OAuthTokenSet {
        await report(.exchanging)
        try Task.checkCancellation()
        guard let payload else { throw OAuthLoginError.startFailed(.transport) }
        return try await client.exchange(payload)
    }

    private func raceAgainstDeadline<Value: Sendable>(
        deadline: ContinuousClock.Instant,
        operation: @Sendable @escaping () async throws -> Value
    ) async throws -> OpenAIRaceResult<Value> {
        try await withThrowingTaskGroup(of: OpenAIRaceResult<Value>.self) { group in
            group.addTask {
                .operation(try await operation())
            }
            group.addTask {
                try await clock.sleep(until: deadline)
                return .deadline
            }

            do {
                guard let first = try await group.next() else {
                    throw OAuthLoginError.deadlineExpired
                }
                group.cancelAll()
                while !group.isEmpty {
                    do {
                        _ = try await group.next()
                    } catch {
                        // The losing child is expected to observe cancellation.
                    }
                }
                try Task.checkCancellation()
                return first
            } catch {
                let winnerError = error
                group.cancelAll()
                while !group.isEmpty {
                    do {
                        _ = try await group.next()
                    } catch {
                        // Drain every child before the winner escapes.
                    }
                }
                try Task.checkCancellation()
                throw winnerError
            }
        }
    }
}
