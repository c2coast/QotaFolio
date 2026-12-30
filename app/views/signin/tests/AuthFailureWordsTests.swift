import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// What a person reads of a sign-in that did not go through: the title, the detail, the line under it, and the one button
/// beside Dismiss, for each way a sign-in can end without an account. Every sentence here is written by hand.
@Suite("The words of a sign-in that did not go through")
struct AuthFailureWordsTests {
    static let now = ContinuousClock.now

    struct Case: Sendable, CustomTestStringConvertible {
        let failure: AccountFlowFailure
        var steps = SignInSteps.browser, provider = "Anthropic"
        let title: String, detail: String
        var supporting: String?
        var actionTitle = ""
        var action = AuthFailurePresentation.Action.none

        var testDescription: String { "\(title), by \(steps)" }
    }

    static let browserRetry = AuthFailurePresentation.Action.retry(enabled: true, accessibilityIdentifier: "qotafolio.auth.anthropic.retry")
    static let codeRetry = AuthFailurePresentation.Action.retry(enabled: true, accessibilityIdentifier: "qotafolio.auth.chatgpt.retry")

    static let cases = [
        Case(failure: .signIn(.browserOpenFailed),
             title: "Couldn't open your browser", detail: "Start a fresh sign-in attempt.",
             actionTitle: "Try again", action: browserRetry),
        Case(failure: .signIn(.startFailed(.unavailable)), steps: .deviceCode, provider: "ChatGPT",
             title: "Device-code sign-in is turned off",
             detail: "QotaFolio can't add this ChatGPT account until its security setting or workspace policy changes.",
             supporting: "QotaFolio only reads usage. It never posts, changes account settings, or signs you out."),
        Case(failure: .signIn(.startFailed(.rateLimited(retryAt: nil))), steps: .deviceCode, provider: "ChatGPT",
             title: "Too many attempts", detail: "Try again shortly.", actionTitle: "Try again", action: codeRetry),
        Case(failure: .signIn(.startFailed(.rateLimited(retryAt: now + .seconds(120)))), steps: .deviceCode, provider: "ChatGPT",
             title: "Too many attempts", detail: "Try again shortly.", supporting: "You can try again in 2m 0s", actionTitle: "Try again",
             action: .retry(enabled: false, accessibilityIdentifier: "qotafolio.auth.chatgpt.retry")),
        Case(failure: .signIn(.startFailed(.transport)), steps: .deviceCode, provider: "ChatGPT",
             title: "Couldn't reach ChatGPT", detail: "Check your connection and try again.", actionTitle: "Try again", action: codeRetry),
        Case(failure: .signIn(.deadlineExpired), steps: .deviceCode, provider: "ChatGPT",
             title: "This sign-in request expired", detail: "Get a new ChatGPT device code to continue.",
             actionTitle: "Get a new code", action: .newCode(accessibilityIdentifier: "qotafolio.auth.chatgpt.getNewCode")),
        Case(failure: .signIn(.deadlineExpired),
             title: "This sign-in request expired", detail: "Start a fresh Anthropic sign-in attempt.",
             actionTitle: "Try again", action: browserRetry),
        Case(failure: .signIn(.denied),
             title: "Sign-in was denied", detail: "Start over when you're ready.", actionTitle: "Start over", action: browserRetry),
        Case(failure: .signIn(.listenerUnavailable),
             title: "Couldn't start the local sign-in listener",
             detail: "Try again. If this persists, restart your Mac.",
             actionTitle: "Try again", action: browserRetry),
        Case(failure: .signIn(.exchangeFailed),
             title: "Couldn't complete sign-in", detail: "The authorization code can't be reused. Start over.",
             actionTitle: "Start over", action: browserRetry),
        Case(failure: .signIn(.scopeNotGranted),
             title: "QotaFolio wasn't given permission to read your usage",
             detail: "Sign in again and approve the request to see your account's quota.",
             actionTitle: "Start over", action: browserRetry),
        Case(failure: .storeFailed,
             title: "Couldn't save your sign-in", detail: "QotaFolio couldn't save the credential to this Mac's Keychain.",
             actionTitle: "Try again", action: browserRetry),
        Case(failure: .storageUnavailable,
             title: "Your Keychain is locked", detail: "Unlock your Mac and try again so QotaFolio can save your sign-in.",
             actionTitle: "Try again", action: browserRetry),
        Case(failure: .alreadyConnected(accountName: "Work"),
             title: "You have already added this account",
             detail: "This sign-in is the same account as Work, so nothing was added."),
        Case(failure: .anotherAccount(accountName: "Work", other: .new),
             title: "This sign-in was for another account",
             detail: "Nothing changed for the account Work. To sign in to it, switch accounts in your browser and reconnect. Or add the other account as a new one.",
             actionTitle: "Add as a new account", action: .addAccount(accessibilityIdentifier: "qotafolio.auth.addAnother")),
        Case(failure: .anotherAccount(accountName: "Work", other: .newInAFullList),
             title: "This sign-in was for another account",
             detail: "Nothing changed for the account Work. To sign in to it, switch accounts in your browser and reconnect."),
        Case(failure: .anotherAccount(accountName: "Personal", other: .listed(name: "Work")),
             title: "This sign-in was for another account",
             detail: "Nothing changed for the account Personal. The sign-in was for the account Work. To sign in to Personal, switch accounts in your browser and reconnect."),
    ]

    @Test("Each says what happened and offers what can be done", arguments: cases)
    func words(_ expected: Case) {
        let shown = AuthFailurePresentation.make(
            failure: expected.failure, steps: expected.steps, providerName: expected.provider, now: Self.now)
        #expect(shown.title == expected.title)
        #expect(shown.detail == expected.detail)
        #expect(shown.supporting == expected.supporting)
        #expect(shown.actionTitle == expected.actionTitle)
        #expect(shown.action == expected.action)
    }

    @Test("A sign-in that landed on another account has something to tell, where nothing failed and nothing changed, and every other went wrong")
    func kinds() {
        let toKnow = Self.cases.filter {
            AuthFailurePresentation.make(failure: $0.failure, steps: $0.steps, providerName: $0.provider, now: Self.now).kind == .toKnow
        }
        #expect(toKnow.map(\.title) == ["You have already added this account", "This sign-in was for another account",
                                         "This sign-in was for another account", "This sign-in was for another account"])
    }

    /// A step that counts nothing down redraws nothing.
    @Test("Only a rate limit counts down")
    func onlyARateLimitWaits() {
        let counting = Self.cases.filter {
            AuthFailurePresentation.make(failure: $0.failure, steps: $0.steps, providerName: $0.provider, now: Self.now).retryWindow != nil
        }
        #expect(counting.map(\.title) == ["Too many attempts", "Too many attempts"])
    }
}
