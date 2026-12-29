import Foundation
import Kit
import QotaFolioModel

public nonisolated protocol BrowserOpening: Sendable {
  func open(_ url: URL) async -> Bool
}

public nonisolated protocol MonotonicClock: Sendable {
  var now: ContinuousClock.Instant { get }
  func sleep(until deadline: ContinuousClock.Instant) async throws
}

public nonisolated extension MonotonicClock {
  func elapsedMS(since start: ContinuousClock.Instant) -> Int {
    let (seconds, attoseconds) = start.duration(to: now).components
    guard seconds > 0 || (seconds == 0 && attoseconds >= 0) else { return 0 }
    guard seconds <= (Int64.max - 1000) / 1000 else { return .max }
    return Int(seconds * 1000 + attoseconds / 1_000_000_000_000_000)
  }
}

public nonisolated protocol RandomBytesGenerating: Sendable {
  func bytes(_ count: Int) -> Data
}

public nonisolated protocol ProviderIdentityFetching: Sendable {
  var provider: Provider { get }
  func fetchIdentity(token: ValidAccessToken) async throws -> ProviderAccountIdentity
}
