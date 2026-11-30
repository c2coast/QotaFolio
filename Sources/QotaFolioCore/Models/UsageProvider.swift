import Foundation

// How one usage request failed, as the polling engine reads it. A provider's sign-in throws it too when
// it asks whose account a grant is, and the sign-ins read Core, which is why it stays here.

public nonisolated enum UsageProviderError: Error, Sendable { case unauthorized; case rateLimited(retryAfter: Duration?); case temporarilyUnavailable; case invalidPayload; case configuration }
