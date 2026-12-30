/// The words of signing in that more than one place writes: a step on screen, the sentence VoiceOver speaks when the step
/// arrives, a failed sign-in's button and the prompts that rename an account. Each is written once, so what a person sees
/// and what another hears cannot come to differ.
nonisolated enum SignInWords {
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
