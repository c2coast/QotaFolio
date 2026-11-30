import Foundation
import Kit
import QotaFolioCore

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

extension UsagePollingEngine {
    /// Asks an account's provider for its usage, once, with one token.
    ///
    /// The request is the provider's own data with the token attached, under the network the trigger may
    /// spend, and it goes out through the one transport, so the endpoint guard admits it or refuses it.
    /// The status decides before any parse, by the rule every provider shares, and only a 200's body
    /// reaches the provider's parser, at the moment the answer came. An answer the parser cannot read is
    /// an unreadable answer, and the bytes the parse failure carries are kept with it.
    func ask(_ account: AccountConfig, token: ValidAccessToken, trigger: PollTrigger) async -> Asked {
        let provider = ProviderParts.of(Kit.Account.Provider(account.provider))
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
            let retryAfter = RetryAfter.parse(response.value(forHTTPHeaderField: "Retry-After"), now: at)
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
}

nonisolated extension URLRequest {
    /// A provider's usage request as it leaves the Mac: the provider's data, each header's parts filled in,
    /// the sign-in's access token as `Authorization: Bearer`, and the network the trigger may spend.
    ///
    /// Absent when it cannot be sent as the data says: a token of another provider, which would carry one
    /// provider's sign-in to the other's server; a sign-in that carries no account for a header that names
    /// one; or a version of the app that a header cannot carry.
    init?(usage: UsageRequest, of provider: AccountProvider, token: ValidAccessToken, appVersion: String, for trigger: PollTrigger) {
        var address = URLComponents()
        (address.scheme, address.host, address.path) = ("https", usage.host, usage.path)
        let (access, signInAccount, signedInTo): (SecretString, SecretString?, AccountProvider) = switch token {
        case .anthropic(let access, _): (access, nil, .anthropic)
        case .openai(let access, let account, _): (access, account, .openai)
        }
        guard signedInTo == provider, let url = address.url else { return nil }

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
                    guard let signInAccount else { return nil }
                    signInAccount.withUnsafeRawValue { value += $0 }
                }
            }
            setValue(value, forHTTPHeaderField: header.name)
        }
        access.withUnsafeRawValue { setValue("Bearer \($0)", forHTTPHeaderField: "Authorization") }
        // The cadence's poll is the only request in this app that recurs whether or not anyone is looking,
        // so it is the only one that asks what the network costs.
        ProviderNetworkConstraints.apply(to: &self, trigger: trigger)
    }
}
