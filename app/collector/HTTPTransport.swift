import Foundation

public nonisolated enum HTTPTransportError: Error, Sendable {
  case responseTooLarge(limit: Int)          // the body passed maxResponseBytes: the read fails there and never buffers past the cap
  case redirectNotFollowed(status: Int)      // any 3xx on a credentialed request: 301, 302, 303, 307 and 308 all fail
                                             // On a usage GET this maps to UsageProviderError.temporarilyUnavailable: the request fails, but to the
                                             // poller it is transient (a CDN or WAF edge answering 3xx recovers), so it is a bounded retry, never
                                             // .configuration and never a suspend. On a refresh the vault treats it as any failed send, temporarily unavailable.
  case transport(underlying: URLError)       // connection, TLS or timeout
  case invalidResponse }

public nonisolated protocol HTTPTransport: Sendable {
  func send(_ request: URLRequest, maxResponseBytes: Int) async throws -> (Data, HTTPURLResponse) }

public nonisolated let TERMINATION_DRAIN_TIMEOUT: Duration = .seconds(2)
