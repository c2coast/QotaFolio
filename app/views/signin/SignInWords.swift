/// The words of signing in that more than one place writes: a step on screen, the sentence VoiceOver speaks when the step
/// arrives, a failed sign-in's button, the prompts that rename an account and the buttons that add one. Each is written once,
/// so what a person sees and what another hears cannot come to differ.
nonisolated enum SignInWords {
    /// The heading of the form that names an account, which VoiceOver speaks when the form arrives.
    static let addAccount = "Add an account"
    /// The heading of the steps after it, for a provider.
    static func signIn(to provider: String) -> String { "Sign in to \(provider)" }

    private static let start = "Starting sign-in"
    /// The first step, under a heading that names the provider.
    static let starting = "\(start)…"
    /// The first step aloud, where no heading names the provider.
    static func starting(to provider: String) -> String { "\(start) to \(provider)" }

    /// The title of a sign-in whose time ran out, in the browser or on a code.
    static let expired = "This sign-in request expired"
    /// The button that takes a code in place of one that ran out.
    static let newCode = "Get a new code"

    /// The label of the field an account's name is typed in, which VoiceOver reads.
    static let accountName = "Account name"
}

/// Why the form is back on screen after a Continue, in the words that he reads and VoiceOver speaks.
nonisolated func addFlowRefusalReason(_ refusal: AddFlowRefusal) -> String {
    switch refusal {
    case .accountLimitReached:
        "QotaFolio holds \(qotaFolioMaximumAccounts) accounts. Remove one before you add another."
    case .accountListUnreadable:
        "QotaFolio cannot read your account list right now. This account was not added."
    }
}

/// Why no account can be added while the list is full, or nil while it has room. The two Add buttons, the panel's `+`
/// and Settings', are dimmed by it and say it in their help, and Settings says it under its button too.
@MainActor func accountLimitReason(_ catalog: any AccountCataloging) -> String? {
    catalog.isFull ? addFlowRefusalReason(.accountLimitReached) : nil
}
