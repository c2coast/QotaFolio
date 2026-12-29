import Foundation
import Kit
import OSLog
import QotaFolioModel

/// How one usage GET ended: in a reading, in a failure, or cancelled.
nonisolated enum UsageResult: Sendable {
    case reading(SentReading)
    case failure(UsageProviderError)
    case cancelled
}

/// One usage GET: how it ended, and the provider's answer whole when one came. The Recorder keeps the
/// answer beside the asking, whatever the result.
nonisolated struct Asked: Sendable {
    let result: UsageResult
    let answer: Data?
}

/// How an asking ended.
nonisolated enum FlightOutcome: Sendable {
    case success(reading: SentReading, attemptedAt: Date)
    case providerFailure(error: UsageProviderError, attemptedAt: Date)
    case vaultFailure(error: TokenVaultError, attemptedAt: Date?)
    /// The provider refused this sign-in after one refresh, or refused again the sign-in it refused before.
    case authorizationRejected(revision: CredentialRevision, attemptedAt: Date)
    /// Cancelled, or past its ceiling.
    case temporaryFailure(attemptedAt: Date?)
}

/// One asking as it ended: how, and the provider's last answer in it, whole.
nonisolated struct Flight: Sendable {
    let outcome: FlightOutcome
    let answer: Data?
}

/// One asking of one account: a valid token, the GET, and after a 401 one refresh and one more GET.
nonisolated struct Asker: Sendable {
    let clock: any PollClock
    let vault: QotaFolioTokenVault
    /// The one transport every usage request leaves through. The app hands it the network under the endpoint guard.
    let transport: any CancellableHTTPTransport
    /// The app's version, by which a provider's request may name the app.
    let appVersion: String
    let log: Logger

    /// Asks once for the account, for `trigger`, and ends by `ceiling` at the latest: a stalled asking is cut there
    /// and ends as a temporary failure. `refused` is the sign-in the provider refused after its refresh before.
    func ask(_ account: AccountConfig, for trigger: PollTrigger, refused: CredentialRevision?, until ceiling: PollInstant) async -> Flight {
        await withTaskGroup(of: Flight?.self) { flights in
            flights.addTask { await self.ask(account, for: trigger, refused: refused) }
            flights.addTask {
                try? await clock.sleep(until: ceiling, tolerance: .seconds(1))
                return nil
            }
            let first = await flights.next() ?? nil
            flights.cancelAll()
            return first ?? Flight(outcome: .temporaryFailure(attemptedAt: nil), answer: nil)
        }
    }

    private func ask(_ account: AccountConfig, for trigger: PollTrigger, refused: CredentialRevision?) async -> Flight {
        let token: ValidAccessToken
        do {
            token = try await vault.getValidToken(accountID: account.id)
        } catch {
            return Flight(outcome: Self.vaultOutcome(error, attemptedAt: nil), answer: nil)
        }
        let first = await get(account, token: token, for: trigger)
        // A 401 is a question, not an answer: the token may simply have been replaced. One refresh and one more GET
        // decide it, unless this very sign-in was refused after its refresh before.
        guard case .authorizationRejected(let revision, let attemptedAt) = first.outcome, revision != refused else { return first }
        let refreshed: ValidAccessToken
        do {
            refreshed = try await vault.refreshAfterUnauthorized(accountID: account.id, rejectedRevision: revision)
        } catch {
            return Flight(outcome: Self.vaultOutcome(error, attemptedAt: attemptedAt), answer: first.answer)
        }
        let second = await get(account, token: refreshed, for: trigger)
        return Flight(outcome: second.outcome, answer: second.answer ?? first.answer)
    }

    /// One GET with one token, read into an outcome. A 401 here says only that the server refused this token.
    private func get(_ account: AccountConfig, token: ValidAccessToken, for trigger: PollTrigger) async -> Flight {
        let attemptedAt = clock.wallNow()
        let asked = await usage(account, token: token, for: trigger)
        let outcome: FlightOutcome = switch asked.result {
        case .reading(let reading): .success(reading: reading, attemptedAt: attemptedAt)
        case .failure(.unauthorized): .authorizationRejected(revision: token.revision, attemptedAt: attemptedAt)
        case .failure(let error): .providerFailure(error: error, attemptedAt: attemptedAt)
        case .cancelled: .temporaryFailure(attemptedAt: attemptedAt)
        }
        return Flight(outcome: outcome, answer: asked.answer)
    }

    /// Asks an account's provider for its usage, once, with one token.
    ///
    /// The request is the provider's own data with the token attached, under the network the trigger may
    /// spend, and it goes out through the one transport, so the endpoint guard admits it or refuses it.
    /// The status decides before any parse, by the rule every provider shares, and only a 200's body
    /// reaches the provider's parser, at the moment the answer came. An answer the parser cannot read is
    /// an unreadable answer, and the bytes the parse failure carries are kept with it.
    func usage(_ account: AccountConfig, token: ValidAccessToken, for trigger: PollTrigger) async -> Asked {
        let provider = ProviderParts.of(Kit.Provider(account.provider))
        guard let request = URLRequest(usage: provider.usage, of: account.provider, token: token, appVersion: appVersion, for: trigger) else {
            return Asked(result: .failure(.configuration), answer: nil)
        }
        // The handle is a detached observation, so cancelling this task would not reach it on its own.
        // The cancellation handler is what stops the request on the wire.
        let handle = transport.start(request, maxResponseBytes: provider.usage.mostBytes)
        let http = await withTaskCancellationHandler {
            await handle.result()
        } onCancel: {
            handle.cancel()
        }
        switch http {
        case .cancelled:
            return Asked(result: .cancelled, answer: nil)
        case .failure(let error):
            return Asked(result: .failure(ProviderUsageErrorPolicy.mapTransportError(error)), answer: nil)
        case .response(let body, let response):
            let at = clock.wallNow()
            let header = response.value(forHTTPHeaderField: "Retry-After")
            let retryAfter = RetryAfter.parse(header, now: at)
            if response.statusCode == 429 {
                // How often a provider lets the numbers be read is not written down anywhere; this line is how we learn it.
                log.notice("\(account.provider.rawValue, privacy: .public) refused a usage asking: status 429, Retry-After \(header ?? "none", privacy: .public)")
            }
            switch ProviderUsageErrorPolicy.disposition(status: response.statusCode, retryAfter: retryAfter) {
            case .fail(let failure):
                return Asked(result: .failure(failure), answer: body)
            case .parseBody:
                do throws(ParseFailure) {
                    return Asked(result: .reading(try provider.parse(body, Kit.AccountID(account.id), at)), answer: body)
                } catch {
                    return Asked(result: .failure(.invalidPayload), answer: error.sent)
                }
            }
        }
    }

    private static func vaultOutcome(_ error: any Error, attemptedAt: Date?) -> FlightOutcome {
        guard let vaultError = error as? TokenVaultError else { return .temporaryFailure(attemptedAt: attemptedAt) }
        return .vaultFailure(error: vaultError, attemptedAt: attemptedAt)
    }
}

nonisolated extension URLRequest {
    /// A provider's usage request as it leaves the Mac: the provider's data, each header's parts filled in,
    /// the sign-in's access token as `Authorization: Bearer`, and the network the trigger may spend.
    ///
    /// Absent when it cannot be sent as the data says: a token of another provider, which would carry one
    /// provider's sign-in to another's server; a sign-in that carries no account for a header that names
    /// one; or a version of the app that a header cannot carry.
    init?(usage: UsageRequest, of provider: AccountProvider, token: ValidAccessToken, appVersion: String, for trigger: PollTrigger) {
        var address = URLComponents()
        (address.scheme, address.host, address.path) = ("https", usage.host, usage.path)
        guard token.provider == provider, let url = address.url else { return nil }

        self.init(url: url)
        httpMethod = usage.method.rawValue
        for header in usage.headers {
            var value = ""
            for part in header.value {
                switch part {
                case .text(let text):
                    value += text
                case .app:
                    guard let app = ProductUserAgent.product(appVersion: appVersion) else { return nil }
                    value += app
                case .signInAccount:
                    guard let signInAccount = token.account else { return nil }
                    signInAccount.withUnsafeRawValue { value += $0 }
                }
            }
            setValue(value, forHTTPHeaderField: header.name)
        }
        token.accessToken.withUnsafeRawValue { setValue("Bearer \($0)", forHTTPHeaderField: "Authorization") }
        // An asking nobody waits for is the only request in this app that recurs whether or not anyone is looking,
        // so it is the only one that asks what the network costs.
        ProviderNetworkConstraints.apply(to: &self, trigger: trigger)
    }
}
