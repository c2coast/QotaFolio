import Foundation

// The sign-in failure taxonomy. Every AccountFlowFailure — including the `.deadlineExpired` branch for each kind of
// sign-in and the DeviceCodeStartFailure.rateLimited retry gate — is projected here, as a pure function of the
// failure, the kind of sign-in, the provider's name and now.
//
// RetryCountdown, the comparable projection, is a pure value beside this one.
//
// The retry gate's deadline is not held here. AddFlowView renders every `.failed` phase from ONE ViewBuilder branch, so
// SwiftUI reuses the view identity across successive failures and a `@State` initial value is discarded for an identity
// that already exists — a second, longer rate-limit failure would inherit the first attempt's already-expired deadline
// and render an ENABLED "Try again" button with no wait text while the provider was still rate-limiting.
// `DeviceCodeStartFailure.rateLimited` carries the ABSOLUTE instant the provider imposed instead. There is nothing here
// to anchor, so there is no anchor to go stale — and two rate limits that differ only in when they arrived are
// different values.

public nonisolated struct AuthFailurePresentation: Equatable, Sendable {
    // The affordance offered for this failure. Each rendering case carries its own permanent accessibility identifier, so the
    // renderer has no optional to unwrap and no path that has to invent one.
    public enum Action: Equatable, Sendable {
        case none
        case retry(enabled: Bool, accessibilityIdentifier: String)
        case newCode(accessibilityIdentifier: String)
        case addAccount(accessibilityIdentifier: String)
    }

    /// What a sign-in that did not go through is to a person. The step draws its mark from it.
    public enum Kind: Equatable, Sendable {
        /// Something went wrong, and the account he wanted is not signed in.
        case wentWrong
        /// Nothing went wrong and nothing changed. The browser signed in to an account he already has, or to another than the
        /// one he was signing in to again, and he is told so.
        case toKnow
    }

    public let kind: Kind
    public let title: String
    public let detail: String
    public let supporting: String?
    public let actionTitle: String
    public let action: Action

    /// The live state of the rate-limit retry gate, or nil for a failure that carries no gate.
    /// The view reads this to decide whether a per-second re-render is worth running. It is a report, not an authority:
    /// the enabled-state in `action` and the copy in `supporting` are already decided from the same derivation.
    public let retryWindow: RetryCountdown.State?

    public init(
        kind: Kind = .wentWrong,
        title: String,
        detail: String,
        supporting: String?,
        actionTitle: String,
        action: Action,
        retryWindow: RetryCountdown.State?
    ) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.supporting = supporting
        self.actionTitle = actionTitle
        self.action = action
        self.retryWindow = retryWindow
    }

    /// The permanent accessibility identifier of the retry affordance, which differs by the kind of sign-in.
    private static func retryAccessibilityIdentifier(
        for steps: SignInSteps
    ) -> String {
        switch steps {
        case .browser: AXIdentifiers.browserRetry
        case .deviceCode: AXIdentifiers.deviceCodeRetry
        }
    }

    /// The failure as the step shows it, for a sign-in of this kind to the provider of this name.
    public static func make(
        failure: AccountFlowFailure,
        steps: SignInSteps,
        providerName: String,
        now: ContinuousClock.Instant
    ) -> AuthFailurePresentation {
        switch failure {
        case .signIn(.browserOpenFailed):
            // On this path the listener and the transaction are already dead, so retry is the ONLY affordance.
            return retryPresentation(
                title: "Couldn't open your browser",
                detail: "Start a fresh sign-in attempt.",
                actionTitle: "Try again",
                steps: steps
            )

        case .signIn(.startFailed(.unavailable)):
            return AuthFailurePresentation(
                title: "Device-code sign-in is turned off",
                detail: "QotaFolio can't add this \(providerName) account until its security setting or workspace policy changes.",
                supporting: "QotaFolio only reads usage. It never posts, changes account settings, or signs you out.",
                actionTitle: "",
                action: .none,
                retryWindow: nil
            )

        case .signIn(.startFailed(.rateLimited(let retryAt))):
            // The retry affordance is DISABLED for a known countdown; the coordinator never auto-retries.
            // The deadline is the provider's own, carried by the failure. It is read, never computed.
            let countdown = RetryCountdown(deadline: retryAt)
            return AuthFailurePresentation(
                title: "Too many attempts",
                detail: "Try again shortly.",
                supporting: countdown.remainingText(at: now),
                actionTitle: "Try again",
                action: .retry(
                    enabled: countdown.isEnabled(at: now),
                    accessibilityIdentifier: retryAccessibilityIdentifier(for: steps)
                ),
                retryWindow: countdown.state(at: now)
            )

        case .signIn(.startFailed(.transport)):
            return retryPresentation(
                title: "Couldn't reach \(providerName)",
                detail: "Check your connection and try again.",
                actionTitle: "Try again",
                steps: steps
            )

        case .signIn(.deadlineExpired):
            if steps == .deviceCode {
                return AuthFailurePresentation(
                    title: SignInWords.expired,
                    detail: "Get a new \(providerName) device code to continue.",
                    supporting: nil,
                    actionTitle: SignInWords.newCode,
                    action: .newCode(accessibilityIdentifier: AXIdentifiers.deviceCodeGetNew),
                    retryWindow: nil
                )
            }
            return retryPresentation(
                title: SignInWords.expired,
                detail: "Start a fresh \(providerName) sign-in attempt.",
                actionTitle: "Try again",
                steps: steps
            )

        case .signIn(.denied):
            return retryPresentation(
                title: "Sign-in was denied",
                detail: "Start over when you're ready.",
                actionTitle: "Start over",
                steps: steps
            )

        case .signIn(.listenerUnavailable):
            return retryPresentation(
                title: "Couldn't start the local sign-in listener",
                detail: "Try again. If this persists, restart your Mac.",
                actionTitle: "Try again",
                steps: steps
            )

        case .signIn(.exchangeFailed):
            return retryPresentation(
                title: "Couldn't complete sign-in",
                detail: "The authorization code can't be reused. Start over.",
                actionTitle: "Start over",
                steps: steps
            )

        case .signIn(.scopeNotGranted):
            // The provider signed the user in and withheld the one permission QotaFolio asks
            // for. "Try again" is the wrong instruction — the same flow grants the same
            // nothing — so the action names what has to change instead.
            return retryPresentation(
                title: "QotaFolio wasn't given permission to read your usage",
                detail: "Sign in again and approve the request to see your account's quota.",
                actionTitle: "Start over",
                steps: steps
            )

        case .storeFailed:
            // The Keychain write was attempted and rejected. Deliberately distinct from .storageUnavailable below.
            return retryPresentation(
                title: "Couldn't save your sign-in",
                detail: "QotaFolio couldn't save the credential to this Mac's Keychain.",
                actionTitle: "Try again",
                steps: steps
            )

        case .alreadyConnected(let accountName):
            // One sentence, and it names the account. There is nothing to retry — the same
            // sign-in grants the same account — so the step offers only its Dismiss button, and
            // nothing was added or changed.
            return toKnow(
                title: "You have already added this account",
                detail: "This sign-in is the same account as \(accountName), so nothing was added."
            )

        case .anotherAccount(let accountName, let other):
            // The same browser grants the same account, so there is nothing to retry here. He came to sign in to the account
            // he pressed Reconnect on, so each says how.
            let title = "This sign-in was for another account"
            switch other {
            case .new:
                return toKnow(
                    title: title,
                    detail: "Nothing changed for the account \(accountName). To sign in to it, switch accounts in your browser and reconnect. Or add the other account as a new one.",
                    actionTitle: "Add as a new account",
                    action: .addAccount(accessibilityIdentifier: AXIdentifiers.authAddAnother)
                )
            case .newInAFullList:
                return toKnow(
                    title: title,
                    detail: "Nothing changed for the account \(accountName). To sign in to it, switch accounts in your browser and reconnect."
                )
            case .listed(let name):
                return toKnow(
                    title: title,
                    detail: "Nothing changed for the account \(accountName). The sign-in was for the account \(name). To sign in to \(accountName), switch accounts in your browser and reconnect."
                )
            }

        case .storageUnavailable:
            // "Could not write NOW" is not "the write failed". This copy is user-actionable and must stay distinct.
            return retryPresentation(
                title: "Your Keychain is locked",
                detail: "Unlock your Mac and try again so QotaFolio can save your sign-in.",
                actionTitle: "Try again",
                steps: steps
            )
        }
    }

    /// A step where nothing went wrong and nothing changed.
    private static func toKnow(title: String, detail: String, actionTitle: String = "", action: Action = .none) -> AuthFailurePresentation {
        AuthFailurePresentation(
            kind: .toKnow, title: title, detail: detail, supporting: nil, actionTitle: actionTitle, action: action, retryWindow: nil)
    }

    private static func retryPresentation(
        title: String,
        detail: String,
        actionTitle: String,
        steps: SignInSteps
    ) -> AuthFailurePresentation {
        AuthFailurePresentation(
            title: title,
            detail: detail,
            supporting: nil,
            actionTitle: actionTitle,
            action: .retry(
                enabled: true,
                accessibilityIdentifier: retryAccessibilityIdentifier(for: steps)
            ),
            retryWindow: nil
        )
    }
}
