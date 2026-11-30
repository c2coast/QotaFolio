import Foundation
import Kit
import QotaFolioCore

/// One address the app may send to for a provider: each provider's usage request, as its `request.swift` says
/// it, and each address its `provider.json` names. The list is the providers' own data, so the guard admits
/// exactly what the providers' folders say, and a new provider's addresses arrive with its folder.
public nonisolated struct ProviderTransportEndpoint: Hashable, Sendable, CustomStringConvertible {
  public let provider: Provider
  /// Its name in the provider's folder: `usage`, or the name `provider.json` gives it, such as `token`.
  public let name: String
  public let method: String
  public let host: String
  public let path: String

  /// The provider's word and the address's name, such as `anthropic.usage`, as a recording names it.
  public var description: String { "\(provider.rawValue).\(name)" }

  /// Every address of every provider, the usage request first.
  public static let all: [ProviderTransportEndpoint] = ProviderParts.all.flatMap { parts in
    let usage = parts.usage
    return [Self(provider: parts.provider, name: "usage", method: usage.method.rawValue, host: usage.host, path: usage.path)]
      + parts.provider.addresses.map { Self(provider: parts.provider, name: $0.name, method: $0.method, host: $0.host, path: $0.path) }
  }

  /// The endpoint a recording or a test names, such as `anthropic.usage`, or none.
  public static func named(_ name: String) -> ProviderTransportEndpoint? {
    all.first { $0.description == name }
  }
}

public nonisolated enum ProviderEndpointPolicy {
  public static func permittedEndpoint(
    for request: URLRequest
  ) -> ProviderTransportEndpoint? {
    ProviderTransportEndpoint.all.first { endpoint in
      permits(request, endpoint: endpoint)
    }
  }

  public static func permits(
    _ request: URLRequest,
    endpoint: ProviderTransportEndpoint
  ) -> Bool {
    guard request.httpMethod == endpoint.method else { return false }
    guard let url = request.url,
          url.baseURL == nil,
          let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else {
      return false
    }

    // Compare both decoded and percent-encoded components. Foundation intentionally normalizes
    // escaped host/path bytes for decoded accessors; accepting only one view would let an encoded
    // alias reach the same network destination without matching the fixed wire spelling.
    guard components.scheme == "https" else { return false }
    guard components.host == endpoint.host,
          components.percentEncodedHost == endpoint.host
    else {
      return false
    }
    guard components.port == nil || components.port == 443 else { return false }
    guard components.path == endpoint.path,
          components.percentEncodedPath == endpoint.path
    else {
      return false
    }
    guard components.user == nil,
          components.percentEncodedUser == nil,
          components.password == nil,
          components.percentEncodedPassword == nil
    else {
      return false
    }
    guard components.query == nil,
          components.percentEncodedQuery == nil,
          components.fragment == nil,
          components.percentEncodedFragment == nil
    else {
      return false
    }
    return true
  }
}

/// What a usage poll is allowed to spend on the network it finds itself on.
///
/// `URLRequest.allowsConstrainedNetworkAccess` and `.allowsExpensiveNetworkAccess` both default
/// to `true`, which means a MacBook tethered to a phone, or one whose Wi-Fi is in Low Data
/// Mode, polls both providers at the ordinary cadence over the path the user asked the system
/// to spare. This is the one finding in the energy audit a user could feel, and it is the one
/// place in the app where the user has already stated a preference to the operating system and
/// the app was not asking.
///
/// The line is the line `PollingPolicy.isAttention(_:)` already draws, because it is the same
/// question: is somebody waiting for this number? A poll the user asked for — the panel opened,
/// Refresh pressed, an account added, a wake, a network coming back — goes out whatever the
/// path costs, because refusing it would answer a person with a blank. A `.scheduled` or
/// `.contextChanged` poll of a menu bar nobody is looking at does not, and the refusal arrives
/// as `URLError.networkUnavailableReason`, which the existing failure backoff already treats as
/// transient. The next attention trigger — including the `.networkRestored` one `NWPathMonitor`
/// delivers — refills the panel.
///
/// **Set per request, not on the session.** A session-wide setting would refuse the poll the
/// user is watching for as readily as the one nobody asked for, and those are exactly the two
/// cases that must differ.
///
/// **Only the usage GET carries this.** Token refresh, revoke, and both halves of the device
/// flow are user-initiated by construction or ride inside a poll that has already been
/// admitted; none of them recurs on a cadence, so constraining them would risk a sign-in on a
/// tethered laptop to save roughly one POST an hour.
public nonisolated enum ProviderNetworkConstraints {
  public static func apply(to request: inout URLRequest, trigger: PollTrigger) {
    let userIsWaiting = PollingPolicy.isAttention(trigger)
    request.allowsConstrainedNetworkAccess = userIsWaiting
    request.allowsExpensiveNetworkAccess = userIsWaiting
  }
}

public nonisolated enum ProviderUsageResponseDisposition: Sendable {
  case parseBody
  case fail(UsageProviderError)
}

public nonisolated enum ProviderUsageErrorPolicy {
  public static func disposition(
    status: Int,
    retryAfter: Duration?
  ) -> ProviderUsageResponseDisposition {
    switch status {
    case 200:
      .parseBody
    case 201...299:
      .fail(.invalidPayload)
    case 401:
      .fail(.unauthorized)
    case 429:
      .fail(.rateLimited(retryAfter: retryAfter))
    default:
      .fail(.temporarilyUnavailable)
    }
  }

  public static func mapTransportError(_ error: HTTPTransportError) -> UsageProviderError {
    switch error {
    case .responseTooLarge:
      .invalidPayload
    case .redirectNotFollowed, .transport, .invalidResponse:
      .temporarilyUnavailable
    }
  }
}
