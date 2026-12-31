nonisolated extension AccountFlowFailure {
    /// Whether a sign-in that failed while it waited for the browser failed because a person came back from there. The app
    /// comes forward for that alone (`SignInMoves`), and a failure with nobody back is said when he is (`SpokenArrival`).
    ///
    /// The step says it for one failure that cannot. When ChatGPT answers that a code was approved, and the answer cannot be
    /// read, the failure is the one of a provider that cannot be reached. So the flow reports `.exchanging` before it, as
    /// for every code that is approved.
    ///
    /// There is no `default`, so a new failure is sorted here before it compiles.
    var someoneCameBack: Bool {
        switch self {
        // He refused there.
        case .signIn(.denied): true
        // He finished there, and what he brought back could not be used or kept.
        case .signIn(.exchangeFailed), .signIn(.scopeNotGranted), .storeFailed, .storageUnavailable, .alreadyConnected, .anotherAccount: true
        // The time ran out, or the Mac slept past the end of it.
        case .signIn(.deadlineExpired): false
        // The port that the browser goes back to is gone.
        case .signIn(.listenerUnavailable): false
        // The network is gone, or ChatGPT's server is in trouble. The other two come before there is a code.
        case .signIn(.startFailed(.transport)), .signIn(.startFailed(.rateLimited)), .signIn(.startFailed(.unavailable)): false
        // No browser opened, so nobody went there.
        case .signIn(.browserOpenFailed): false
        }
    }
}
