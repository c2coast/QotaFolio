#if DEBUG
import Foundation
import QotaFolioCore
import Synchronization

/// The player: the one transport of the stage, under the endpoint guard, which answers every request
/// the real wiring sends from a recording and sends nothing anywhere.
///
/// It tells whose request it is by the tokens in it. A request that carries a token of an account of
/// the recording, in its `Authorization` header or its body, takes that account's answers for its
/// endpoint; the tokens a reply hands out, a renewed sign-in's, are that account's from then on. A
/// request that names no account takes the sign-in's answers. Each request takes the next answer of
/// its list, and the last answer answers every request after it. A request with no answer fails as
/// an unreachable server, and the player says so, by its endpoint and whose it was.
///
/// A reply goes through what the URLSession transport does to one: a redirect is not followed, and a
/// body past the request's limit is refused.
public nonisolated final class Player: CancellableHTTPTransport {
    /// One answer of a recording.
    public enum Answer: Hashable, Sendable {
        case reply(status: Int, headers: [String: String], body: Data)
        case failure(Failure)
        /// The request is never answered, until it is cancelled.
        case hold

        /// A transport error, by the name a recording gives it.
        public enum Failure: String, CaseIterable, Sendable {
            case timedOut, notConnectedToInternet, networkConnectionLost, cannotFindHost, cannotConnectToHost, invalidResponse

            var error: HTTPTransportError {
                switch self {
                case .timedOut: .transport(underlying: URLError(.timedOut))
                case .notConnectedToInternet: .transport(underlying: URLError(.notConnectedToInternet))
                case .networkConnectionLost: .transport(underlying: URLError(.networkConnectionLost))
                case .cannotFindHost: .transport(underlying: URLError(.cannotFindHost))
                case .cannotConnectToHost: .transport(underlying: URLError(.cannotConnectToHost))
                case .invalidResponse: .invalidResponse
                }
            }
        }
    }

    /// Whose a request is: an account of the recording, by its name, or the sign-in.
    public enum Caller: Hashable, Sendable, CustomStringConvertible {
        case account(String)
        case signIn

        public var description: String {
            switch self {
            case .account(let name): name
            case .signIn: "sign-in"
            }
        }
    }

    /// A request the recording has no answer for.
    public struct Unanswered: Hashable, Sendable {
        public let caller: Caller
        public let endpoint: ProviderTransportEndpoint?
    }

    private struct State {
        var tokens: [String: String]
        var next: [Caller: [ProviderTransportEndpoint: Int]] = [:]
        var unanswered: [Unanswered] = []
    }

    private let answers: [Caller: [ProviderTransportEndpoint: [Answer]]]
    private let state: Mutex<State>
    private let say: @Sendable (String) -> Void

    /// `say` hears one line for each request: what was answered, or what was not.
    public init(recording: Recording, say: @escaping @Sendable (String) -> Void) {
        var answers: [Caller: [ProviderTransportEndpoint: [Answer]]] = [.signIn: recording.signInAnswers]
        var tokens: [String: String] = [:]
        for account in recording.accounts {
            answers[.account(account.name)] = account.answers
            for token in [account.signIn?.access, account.signIn?.refresh].compactMap(\.self) {
                tokens[token] = account.name
            }
        }
        self.answers = answers
        self.state = Mutex(State(tokens: tokens))
        self.say = say
    }

    /// Every request so far that had no answer, in the order they came.
    public var unanswered: [Unanswered] {
        state.withLock { $0.unanswered }
    }

    public func start(_ request: URLRequest, id: UsageRequestID, maxResponseBytes: Int) -> CancellableHTTPRequest {
        let endpoint = ProviderEndpointPolicy.permittedEndpoint(for: request)
        let (caller, answer, number) = state.withLock { state in
            let caller = Self.caller(of: request, tokens: state.tokens)
            guard let endpoint, let list = answers[caller]?[endpoint] else {
                state.unanswered.append(Unanswered(caller: caller, endpoint: endpoint))
                return (caller, Answer?.none, 0)
            }
            let index = state.next[caller, default: [:]][endpoint, default: 0]
            state.next[caller, default: [:]][endpoint] = index + 1
            let answer = list[min(index, list.count - 1)]
            if case .account(let name) = caller, case .reply(_, _, let body) = answer {
                for token in Self.handedOut(in: body) { state.tokens[token] = name }
            }
            return (caller, answer, index + 1)
        }
        let named = endpoint.map { "\($0)" } ?? "no endpoint"
        guard let answer else {
            say("QF_UNANSWERED \(caller) \(named): the recording has no answer for it")
            return CancellableHTTPRequest(id: id, terminal: .failure(.transport(underlying: URLError(.resourceUnavailable))))
        }
        switch answer {
        case .reply(let status, let headers, let body):
            say("QF_PLAYED \(caller) \(named) #\(number) \(status)")
            if (300..<400).contains(status) {
                return CancellableHTTPRequest(id: id, terminal: .failure(.redirectNotFollowed(status: status)))
            }
            guard body.count <= maxResponseBytes else {
                return CancellableHTTPRequest(id: id, terminal: .failure(.responseTooLarge(limit: maxResponseBytes)))
            }
            guard let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)
            else {
                return CancellableHTTPRequest(id: id, terminal: .failure(.invalidResponse))
            }
            return CancellableHTTPRequest(id: id, terminal: .response(body, response))
        case .failure(let failure):
            say("QF_PLAYED \(caller) \(named) #\(number) \(failure.rawValue)")
            return CancellableHTTPRequest(id: id, terminal: .failure(failure.error))
        case .hold:
            say("QF_PLAYED \(caller) \(named) #\(number) hold")
            return CancellableHTTPRequest(id: id) {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(3600))
                }
                return .cancelled
            }
        }
    }

    /// The account whose token the request carries, or the sign-in.
    private static func caller(of request: URLRequest, tokens: [String: String]) -> Caller {
        let said = (request.value(forHTTPHeaderField: "Authorization") ?? "") + " " + String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        let words = said.split { !($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
        return words.lazy.compactMap { tokens[String($0)] }.first.map(Caller.account) ?? .signIn
    }

    /// The tokens a reply hands out, as OAuth names them.
    private static func handedOut(in body: Data) -> [String] {
        guard let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return [] }
        return ["access_token", "refresh_token"].compactMap { object[$0] as? String }
    }
}
#endif
