import Foundation

// How one usage request failed, as the polling engine reads it. The providers' parsers throw it too,
// which is why it stays in Core. Every value type a request produces lives in `QotaFolioModel`, so the
// `qota` command can decode a snapshot without linking any of this.

public nonisolated enum UsageProviderError: Error, Sendable { case unauthorized; case rateLimited(retryAfter: Duration?); case temporarilyUnavailable; case invalidPayload; case configuration }
