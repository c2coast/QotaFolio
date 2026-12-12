import QotaFolioCore

extension AccountFlowPhase {
    /// A sign-in that is under way: it waits on the person in the browser or on a code, or it is finishing. The app
    /// must not quit under it, so a new version waits to install until it is over. Naming an account happens in the
    /// panel, which holds the install by itself, and a sign-in that connected or failed is over: a failure can stay
    /// shown after the panel hides, and Sparkle looks for nothing more while an install waits.
    public var holdsAnUpdate: Bool {
        switch self {
        case .starting, .waitingInBrowser, .awaitingDeviceCode, .exchanging, .storing: true
        case .naming, .connected, .failed: false
        }
    }
}
