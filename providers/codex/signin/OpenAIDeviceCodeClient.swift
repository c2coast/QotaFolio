import Foundation

private nonisolated struct OpenAIClientIDRequestDTO: Encodable, Sendable {
    let client_id: String
}

nonisolated struct OpenAIDevicePollRequestDTO: Encodable, Sendable {
    let device_auth_id: SecretString
    let user_code: String
}

nonisolated struct OpenAIDeviceCodeClient: Sendable {
    nonisolated struct Start: Sendable {
        let deviceAuthID: SecretString
        let userCode: String   // deliberately displayable: the person types this code on the provider's page; see OpenAIDeviceFlowDTO
        let interval: Duration
        /// When the server says the code stops working, when it said. The caller bounds its
        /// own polling with `OpenAIWire.deviceDeadline` only when this is absent or already past.
        let expiresAt: Date?
    }

    nonisolated enum PollStep: Sendable {
        case pending
        case slowDown
        /// He typed the code and approved. Nil when the answer is ChatGPT's and holds no grant that can be read.
        case authorized(OpenAIDevicePollDTO?)
    }

    let transport: any HTTPTransport
    let clock: any MonotonicClock
    private let now: @Sendable () -> Date
    let log: any RedactingLog

    init(
        transport: any HTTPTransport,
        clock: any MonotonicClock,
        now: @escaping @Sendable () -> Date,
        log: any RedactingLog
    ) {
        self.transport = transport
        self.clock = clock
        self.now = now
        self.log = log
    }

    func usercode() async throws -> Start {
        let request: URLRequest
        do {
            request = try Self.jsonRequest(
                url: OpenAIWire.deviceStart.url,
                body: OpenAIClientIDRequestDTO(client_id: OpenAIWire.clientID)
            )
        } catch {
            throw OAuthLoginError.startFailed(.transport)
        }

        try Task.checkCancellation()
        let started = clock.now

        do {
            let response = try await transport.send(
                request,
                maxResponseBytes: CREDENTIAL_POST_MAX_BYTES
            )
            try Task.checkCancellation()

            let body = response.0
            let http = response.1
            switch http.statusCode {
            case 200:
                guard
                    let dto = try? JSONDecoder().decode(OpenAIDeviceUsercodeDTO.self, from: body),
                    let deviceAuthID = dto.deviceAuthID,
                    !deviceAuthID.isEmpty,
                    let userCode = dto.userCode,
                    !userCode.isEmpty,
                    let interval = dto.interval,
                    interval > 0
                else {
                    emit(
                        operation: .deviceAuthStart,
                        outcome: .transient,
                        host: OpenAIWire.deviceStart.host,
                        path: OpenAIWire.deviceStart.path,
                        started: started,
                        response: response
                    )
                    throw OAuthLoginError.startFailed(.transport)
                }

                emit(
                    operation: .deviceAuthStart,
                    outcome: .ok,
                    host: OpenAIWire.deviceStart.host,
                    path: OpenAIWire.deviceStart.path,
                    started: started,
                    response: response
                )
                return Start(
                    deviceAuthID: deviceAuthID,
                    userCode: userCode,
                    interval: .seconds(interval),
                    expiresAt: dto.expiresAt
                )

            case 404:
                emit(
                    operation: .deviceAuthStart,
                    outcome: .permanent,
                    host: OpenAIWire.deviceStart.host,
                    path: OpenAIWire.deviceStart.path,
                    started: started,
                    response: response
                )
                throw OAuthLoginError.startFailed(.unavailable)

            case 429:
                emit(
                    operation: .deviceAuthStart,
                    outcome: .transient,
                    host: OpenAIWire.deviceStart.host,
                    path: OpenAIWire.deviceStart.path,
                    started: started,
                    response: response
                )
                // The deadline the provider imposed, fixed HERE, at the one moment the response and the clock are both in
                // hand. Everything downstream carries this instant unchanged; no consumer recomputes it or re-anchors it.
                let retryAt = RetryAfter.parse(
                    http.value(forHTTPHeaderField: "Retry-After"),
                    now: now()
                ).map { clock.now.advanced(by: $0) }
                throw OAuthLoginError.startFailed(.rateLimited(retryAt: retryAt))

            default:
                emit(
                    operation: .deviceAuthStart,
                    outcome: .transient,
                    host: OpenAIWire.deviceStart.host,
                    path: OpenAIWire.deviceStart.path,
                    started: started,
                    response: response
                )
                throw OAuthLoginError.startFailed(.transport)
            }
        } catch let error as CancellationError {
            throw error
        } catch let error as OAuthLoginError {
            throw error
        } catch is HTTPTransportError {
            try Task.checkCancellation()
            emit(
                operation: .deviceAuthStart,
                outcome: .transient,
                host: OpenAIWire.deviceStart.host,
                path: OpenAIWire.deviceStart.path,
                started: started
            )
            throw OAuthLoginError.startFailed(.transport)
        } catch {
            try Task.checkCancellation()
            emit(
                operation: .deviceAuthStart,
                outcome: .transient,
                host: OpenAIWire.deviceStart.host,
                path: OpenAIWire.deviceStart.path,
                started: started
            )
            throw OAuthLoginError.startFailed(.transport)
        }
    }

    /// Asks whether the person has typed the code. What says nothing of him is "not yet": a network that is down, which it is
    /// for a moment after the Mac wakes, and a server in trouble. He may have the page open on his phone, so the asking goes
    /// on, and the code's own deadline ends it.
    func poll(_ start: Start) async throws -> PollStep {
        let request: URLRequest
        do {
            request = try Self.jsonRequest(
                url: OpenAIWire.devicePoll.url,
                body: OpenAIDevicePollRequestDTO(
                    device_auth_id: start.deviceAuthID,
                    user_code: start.userCode
                )
            )
        } catch {
            throw OAuthLoginError.startFailed(.transport)
        }

        try Task.checkCancellation()
        let started = clock.now

        do {
            let response = try await transport.send(
                request,
                maxResponseBytes: CREDENTIAL_POST_MAX_BYTES
            )
            try Task.checkCancellation()

            let body = response.0
            let http = response.1
            switch http.statusCode {
            case 200:
                // An answer that is no JSON object is not ChatGPT's: a proxy's own page, for one. It says nothing of him.
                guard let dto = try? JSONDecoder().decode(OpenAIDevicePollDTO.self, from: body) else {
                    emit(
                        operation: .deviceAuthPoll,
                        outcome: .permanent,
                        host: OpenAIWire.devicePoll.host,
                        path: OpenAIWire.devicePoll.path,
                        started: started,
                        response: response
                    )
                    throw OAuthLoginError.startFailed(.transport)
                }
                guard
                    let authorizationCode = dto.authorizationCode,
                    !authorizationCode.isEmpty,
                    let codeChallenge = dto.codeChallenge,
                    !codeChallenge.isEmpty,
                    let codeVerifier = dto.codeVerifier,
                    !codeVerifier.isEmpty
                else {
                    emit(
                        operation: .deviceAuthPoll,
                        outcome: .permanent,
                        host: OpenAIWire.devicePoll.host,
                        path: OpenAIWire.devicePoll.path,
                        started: started,
                        response: response
                    )
                    return .authorized(nil)
                }

                emit(
                    operation: .deviceAuthPoll,
                    outcome: .ok,
                    host: OpenAIWire.devicePoll.host,
                    path: OpenAIWire.devicePoll.path,
                    started: started,
                    response: response
                )
                return .authorized(dto)

            case 403, 404, 500...599:
                emit(
                    operation: .deviceAuthPoll,
                    outcome: .transient,
                    host: OpenAIWire.devicePoll.host,
                    path: OpenAIWire.devicePoll.path,
                    started: started,
                    response: response
                )
                return .pending

            case 429:
                emit(
                    operation: .deviceAuthPoll,
                    outcome: .transient,
                    host: OpenAIWire.devicePoll.host,
                    path: OpenAIWire.devicePoll.path,
                    started: started,
                    response: response
                )
                return .slowDown

            default:
                emit(
                    operation: .deviceAuthPoll,
                    outcome: .permanent,
                    host: OpenAIWire.devicePoll.host,
                    path: OpenAIWire.devicePoll.path,
                    started: started,
                    response: response
                )
                throw OAuthLoginError.startFailed(.transport)
            }
        } catch let error as CancellationError {
            throw error
        } catch let error as OAuthLoginError {
            throw error
        } catch is HTTPTransportError {
            try Task.checkCancellation()
            emit(
                operation: .deviceAuthPoll,
                outcome: .transient,
                host: OpenAIWire.devicePoll.host,
                path: OpenAIWire.devicePoll.path,
                started: started
            )
            return .pending
        } catch {
            try Task.checkCancellation()
            emit(
                operation: .deviceAuthPoll,
                outcome: .transient,
                host: OpenAIWire.devicePoll.host,
                path: OpenAIWire.devicePoll.path,
                started: started
            )
            throw OAuthLoginError.startFailed(.transport)
        }
    }
}
