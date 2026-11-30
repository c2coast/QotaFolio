import AppKit
import Foundation
import QotaFolioCore

public nonisolated struct SystemMonotonicClock: MonotonicClock {
  public init() {}

  public var now: ContinuousClock.Instant {
    ContinuousClock.now
  }

  public func sleep(until deadline: ContinuousClock.Instant) async throws {
    try await ContinuousClock().sleep(until: deadline)
  }
}

public nonisolated struct SystemRandomBytes: RandomBytesGenerating {
  public init() {}

  public func bytes(_ count: Int) -> Data {
    guard count > 0 else { return Data() }
    var generator = SystemRandomNumberGenerator()
    return Data((0..<count).map { _ in
      UInt8.random(in: .min ... .max, using: &generator)
    })
  }
}

public nonisolated struct WorkspaceBrowserOpener: BrowserOpening {
  private let openWorkspace: @MainActor @Sendable (URL) -> Bool

  public init() {
    openWorkspace = { url in
      NSWorkspace.shared.open(url)
    }
  }

  init(openWorkspace: @escaping @MainActor @Sendable (URL) -> Bool) {
    self.openWorkspace = openWorkspace
  }

  public func open(_ url: URL) async -> Bool {
    await MainActor.run {
      guard !Task.isCancelled else { return false }
      return openWorkspace(url)
    }
  }
}
