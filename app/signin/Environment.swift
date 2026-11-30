import Foundation
import QotaFolioCore

/// What every provider's sign-in flow is built on: the network under the endpoint guard, the app's
/// version, the app's clock, the Mac's monotonic clock and random bytes, the browser and the log.
public nonisolated struct ProviderEnvironment: Sendable {
  public let transport: any HTTPTransport
  public let appVersion: String
  public let now: @Sendable () -> Date
  public let clock: any MonotonicClock
  public let random: any RandomBytesGenerating
  public let browser: any BrowserOpening
  public let log: any RedactingLog

  public init(
    transport: any HTTPTransport,
    appVersion: String,
    now: @escaping @Sendable () -> Date,
    clock: any MonotonicClock,
    random: any RandomBytesGenerating,
    browser: any BrowserOpening,
    log: any RedactingLog
  ) {
    self.transport = transport
    self.appVersion = appVersion
    self.now = now
    self.clock = clock
    self.random = random
    self.browser = browser
    self.log = log
  }
}
