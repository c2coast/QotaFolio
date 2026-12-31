nonisolated extension AccountFlowFailure {
    /// Whether a sign-in that failed while it waited for the browser failed because a person came back from there. Of the
    /// failures, only these bring the app forward (`SignInMoves`). A failure with nobody back waits, and is said when he
    /// returns to the panel or Settings (`SpokenArrival`).
    ///
    /// One failure cannot tell this by itself. ChatGPT can say that a code was approved in an answer that cannot be read, and
    /// the failure is then the same as for a ChatGPT that cannot be reached. So the flow reports the finishing step first,
    /// `.exchanging`, as for every approved code. That step says that he came back, and `someoneCameBack` is false for the
    /// failure after it.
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
        // ChatGPT, or a proxy in its place, answered an asking about the code with something that says nothing of him. A lost
        // network and a server in trouble do not end the wait.
        case .signIn(.startFailed(.transport)): false
        // Too many attempts, or codes are turned off: ChatGPT gave no code, so nobody was sent anywhere.
        case .signIn(.startFailed(.rateLimited)), .signIn(.startFailed(.unavailable)): false
        // No browser opened, so nobody went there.
        case .signIn(.browserOpenFailed): false
        }
    }
}
