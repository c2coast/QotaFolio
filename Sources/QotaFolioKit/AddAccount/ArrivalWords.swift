import Kit

/// A device code as it is heard, one character at a time, because the person has to type it into a page: `A1B2-C3D4` read as
/// a word is a noise. The step gives it to VoiceOver as the code's value and the sentence of its arrival ends with it, so
/// what he reads off the element and what he hears cannot be two codes.
nonisolated func spokenDeviceCode(_ userCode: String) -> String {
    userCode.map { character in
        character == "-" ? "hyphen" : String(character)
    }.joined(separator: ", ")
}

/// What VoiceOver says when a step of a sign-in arrives, or nil for a step that has nothing worth hearing.
///
/// A sighted person sees the place change. One who uses VoiceOver stands on a control that the change has taken away, and
/// nothing tells him what came in its stead. This is that sentence.
///
/// `.exchanging` and `.storing` say nothing on purpose. They follow each other while he is still in his browser, they offer
/// nothing to do, and what stands before and after them is said: that QotaFolio waits, and how it ended. Each announcement
/// cuts off the one before it, so a commentary on them would break up the sentence that matters.
///
/// A sign-in that ends well has no step. Its sentence is `ConnectedWord`'s.
///
/// - Parameters:
///   - provider: whom the sign-in is to. A sentence names it, and its kind of sign-in chooses the words of a failure.
///   - now: read by the failure's words alone, whose rate limit counts down.
nonisolated func addFlowArrivalAnnouncement(
    _ phase: AccountFlowPhase,
    provider: Provider,
    now: ContinuousClock.Instant
) -> String? {
    switch phase {
    case .naming:
        return SignInWords.addAccount

    case .starting:
        // The answer to Continue. The press takes its own button away, so without this it would be the one press here that
        // says nothing.
        return SignInWords.starting(to: provider.name)

    case .waitingInBrowser(let authorizationURL):
        // It sends him to his browser, and says that QotaFolio waits for him. Only the host is spoken: the rest of the
        // address holds the sign-in's own secrets, which are shown nowhere.
        return "Finish signing in to \(authorizationURL.host() ?? authorizationURL.absoluteString) in your browser. QotaFolio is waiting."

    case .awaitingDeviceCode(let userCode, _, _):
        // What to do comes first and the code last, so that nothing follows the characters he is writing down.
        return "Enter this code on the \(provider.name) authorization page in your browser: \(spokenDeviceCode(userCode))"

    case .exchanging, .storing:
        return nil

    case .failed(let failure):
        let shown = AuthFailurePresentation.make(
            failure: failure, steps: ProviderSignIn.of(provider).steps, providerName: provider.name, now: now
        )
        // The title of a failure says that it failed. The title of a thing to know leaves open whether something failed. The
        // eye has the answer from the mark, and the ear from the detail, so that is spoken too: what changed, and what to do.
        return switch shown.kind {
        case .wentWrong: shown.title
        case .toKnow: "\(shown.title). \(shown.detail)"
        }
    }
}
