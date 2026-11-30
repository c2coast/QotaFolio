import Foundation

/// A provider's usage request, as data: where it goes, what it says, and how long an answer it takes.
/// The provider writes it in its `request.swift`, and the Collector sends it. The Collector attaches the
/// sign-in's access token as `Authorization: Bearer`, fills in each part of a header that the data leaves
/// to the sign-in or to the app, and refuses an answer past `mostBytes` while it arrives. So a provider
/// sends nothing and never sees a token.
public struct UsageRequest: Hashable, Sendable {
    /// The server, such as `api.anthropic.com`. The request goes over HTTPS to its default port.
    public let host: String
    /// The path, such as `/api/oauth/usage`. A usage request has no query.
    public let path: String
    public let method: Method
    /// Every header but `Authorization`, which the Collector attaches.
    public let headers: [Header]
    /// The most bytes the answer may have.
    public let mostBytes: Int

    public init(host: String, path: String, method: Method = .get, headers: [Header], mostBytes: Int) {
        (self.host, self.path, self.method, self.headers, self.mostBytes) = (host, path, method, headers, mostBytes)
    }

    /// A usage request carries no body, so it is a GET.
    public enum Method: String, Hashable, Sendable {
        case get = "GET"
    }

    /// One header: its name, and its value as the parts it is made of, in order.
    public struct Header: Hashable, Sendable {
        public let name: String
        public let value: [Part]

        public init(_ name: String, _ value: Part...) {
            (self.name, self.value) = (name, value)
        }
    }

    /// One part of a header's value. Text is written in the data; the other parts are the app's and the
    /// sign-in's, which the Collector knows and the provider does not.
    public enum Part: Hashable, Sendable, ExpressibleByStringLiteral {
        /// Text, as written.
        case text(String)
        /// The app's own name and version as one product token, such as `QotaFolio/1.4.0`.
        case app
        /// The provider's own id for the account a sign-in belongs to, which the sign-in carries, as a
        /// ChatGPT sign-in carries its account's. A sign-in that carries none cannot send the request.
        case signInAccount

        public init(stringLiteral text: String) {
            self = .text(text)
        }
    }
}
