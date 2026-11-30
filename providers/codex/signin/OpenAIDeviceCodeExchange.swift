import Foundation
import QotaFolioCore

nonisolated extension OpenAIDeviceCodeClient {
    func exchange(_ payload: OpenAIDevicePollDTO) async throws -> OAuthTokenSet {
        guard
            let authorizationCode = payload.authorizationCode,
            !authorizationCode.isEmpty,
            let codeChallenge = payload.codeChallenge,
            !codeChallenge.isEmpty,
            let codeVerifier = payload.codeVerifier,
            !codeVerifier.isEmpty
        else {
            throw OAuthLoginError.exchangeFailed
        }
        _ = codeChallenge

        var request = Self.formRequest(url: OpenAIWire.token.url)
        // Both halves of the grant are unwrapped only inside this nested scope, and only to be
        // encoded into the form body. Neither raw value outlives the assignment.
        authorizationCode.withUnsafeRawValue { rawCode in
            codeVerifier.withUnsafeRawValue { rawVerifier in
                request.httpBody = Self.formBody([
                    ("grant_type", "authorization_code"),
                    ("code", rawCode),
                    ("redirect_uri", OpenAIWire.exchangeRedirectURI),
                    ("client_id", OpenAIWire.clientID),
                    ("code_verifier", rawVerifier),
                ])
            }
        }

        try Task.checkCancellation()
        let started = clock.now

        do {
            let response = try await transport.send(
                request,
                maxResponseBytes: CREDENTIAL_POST_MAX_BYTES
            )
            try Task.checkCancellation()

            guard response.1.statusCode == 200 else {
                emit(
                    operation: .exchange,
                    outcome: .permanent,
                    host: OpenAIWire.token.host,
                    path: OpenAIWire.token.path,
                    started: started,
                    response: response
                )
                throw OAuthLoginError.exchangeFailed
            }
            guard let tokens = OpenAILoginTokenDecoder.decodeLoginTokens(body: response.0) else {
                emit(
                    operation: .exchange,
                    outcome: .permanent,
                    host: OpenAIWire.token.host,
                    path: OpenAIWire.token.path,
                    started: started,
                    response: response
                )
                throw OAuthLoginError.exchangeFailed
            }

            emit(
                operation: .exchange,
                outcome: .ok,
                host: OpenAIWire.token.host,
                path: OpenAIWire.token.path,
                started: started,
                response: response
            )
            return tokens
        } catch let error as CancellationError {
            throw error
        } catch let error as OAuthLoginError {
            throw error
        } catch is HTTPTransportError {
            try Task.checkCancellation()
            emit(
                operation: .exchange,
                outcome: .transient,
                host: OpenAIWire.token.host,
                path: OpenAIWire.token.path,
                started: started
            )
            throw OAuthLoginError.exchangeFailed
        } catch {
            try Task.checkCancellation()
            emit(
                operation: .exchange,
                outcome: .transient,
                host: OpenAIWire.token.host,
                path: OpenAIWire.token.path,
                started: started
            )
            throw OAuthLoginError.exchangeFailed
        }
    }
}
