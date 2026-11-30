// The most bytes the app reads of the answer to a credential request: a sign-in, a refresh, a revoke.
// It stays in Core, apart from the transport in app/collector, because the providers' sign-ins read it, and
// they read Core and not the Collector.
public nonisolated let CREDENTIAL_POST_MAX_BYTES: Int = 64 * 1024
