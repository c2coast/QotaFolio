import Kit
import SwiftUI

/// The step of a sign-in that did not go through. `AuthFailurePresentation` says what each failure is to a person, its
/// title, its sentences and its button, and this draws it.
///
/// It holds no state. `AddFlowView` draws every failure from one branch, so SwiftUI keeps one view from a failure to the
/// next, and a value kept here would be the previous failure's. The end of a rate limit comes inside the failure, and each
/// draw works out the wait from it and the clock.
struct AuthFailureStep: View {
    let failure: AccountFlowFailure
    let provider: Provider
    let retry: () -> Void
    let requestNewDeviceCode: () -> Void
    let addAccount: () -> Void
    let dismiss: () -> Void

    @Environment(\.surfaceIsOnScreen) private var surfaceIsOnScreen
    @Environment(\.appClock) private var clock

    var body: some View {
        let presentation = makePresentation(now: ContinuousClock.now)
        Group {
            // A wait is the one thing here that changes with time, so only a wait is drawn again each second, and no more once
            // the draw that gives the button back is done. The ticks say when to draw. What is drawn is worked out each time
            // from the moment that the provider named.
            if surfaceIsOnScreen, case .waiting(let remainingSeconds)? = presentation.retryWindow {
                Countdown(Ticks.ofWait(from: clock.macTime(of: clock.now()), seconds: remainingSeconds)) { _ in
                    content(makePresentation(now: ContinuousClock.now))
                }
            } else {
                content(presentation)
            }
        }
    }

    private func makePresentation(now: ContinuousClock.Instant) -> AuthFailurePresentation {
        AuthFailurePresentation.make(
            failure: failure, steps: ProviderSignIn.of(provider).steps, providerName: provider.name, now: now
        )
    }

    private func content(_ presentation: AuthFailurePresentation) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label {
                Text(presentation.title)
                    .font(.title3.weight(.semibold))
            } icon: {
                mark(of: presentation.kind)
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(AXIdentifiers.authError)

            Text(presentation.detail)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let supporting = presentation.supporting {
                Text(supporting)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("Dismiss", action: dismiss)
                    .keyboardShortcut(.cancelAction)
                    .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                    .accessibilityIdentifier(AXIdentifiers.authDismissFailure)

                Spacer()

                switch presentation.action {
                case .none:
                    EmptyView()
                case .retry(let enabled, let accessibilityIdentifier):
                    actionButton(
                        title: presentation.actionTitle,
                        accessibilityIdentifier: accessibilityIdentifier,
                        action: retry
                    )
                    .disabled(!enabled)
                case .newCode(let accessibilityIdentifier):
                    actionButton(
                        title: presentation.actionTitle,
                        accessibilityIdentifier: accessibilityIdentifier,
                        action: requestNewDeviceCode
                    )
                case .addAccount(let accessibilityIdentifier):
                    actionButton(
                        title: presentation.actionTitle,
                        systemImage: "plus",
                        accessibilityIdentifier: accessibilityIdentifier,
                        action: addAccount
                    )
                }
            }
        }
    }

    /// Red marks a failure. Ink, the color of the sentence under it, marks a thing to know, because nothing failed and
    /// nothing here may alarm. Both marks are filled and of one weight, so the step is one step in two moods. VoiceOver does
    /// not depend on the mark: the sentence that `addFlowArrivalAnnouncement` speaks carries the difference.
    @ViewBuilder private func mark(of kind: AuthFailurePresentation.Kind) -> some View {
        switch kind {
        case .wentWrong:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        case .toKnow:
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.secondary)
        }
    }

    private func actionButton(
        title: String,
        systemImage: String = "arrow.clockwise",
        accessibilityIdentifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
        }
        .buttonStyle(.borderedProminent)
        .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}
