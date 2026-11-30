import Foundation

// How one usage request failed, as the polling engine reads it. Claude's profile client and parser and
// the ChatGPT identity throw it too, and they read Core, which is why it stays here.

public nonisolated enum UsageProviderError: Error, Sendable { case unauthorized; case rateLimited(retryAfter: Duration?); case temporarilyUnavailable; case invalidPayload; case configuration }
