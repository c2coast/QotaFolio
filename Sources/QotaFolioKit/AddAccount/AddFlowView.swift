import SwiftUI
import Kit

public struct AddFlowView: View {
    private let addFlow: any AddFlowPresenting

    @State private var name = ""
    @State private var selectedProvider: Provider = Provider.all[0]
    /// What this view has said of the sign-in. The two triggers below can both fire for one arrival, and it is said once.
    @State private var spoken = SpokenArrival()

    /// Whether this rendering of the flow is the one the user can see.
    ///
    /// The add flow has TWO surfaces and both stay live: the panel renders it, and the Settings
    /// window renders it in a sheet after Settings has hidden the panel. Each surface answers this
    /// for itself, so the flow does not have to work out which one it is standing on: a countdown
    /// that copies the underlying panel flag instead freezes on the Settings surface.
    @Environment(\.surfaceIsOnScreen) private var surfaceIsOnScreen

    public init(addFlow: any AddFlowPresenting) {
        self.addFlow = addFlow
    }

    public var body: some View {
        Group {
            if let phase = addFlow.activeFlow {
                phaseView(phase)
                    .padding(PanelMetrics.cardPadding + 4)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background { PanelPlate() }
            }
        }
        .padding(PanelMetrics.panelPadding)
        .frame(maxWidth: .infinity, minHeight: 280, alignment: .topLeading)
        // TWO TRIGGERS, ONE ANNOUNCEMENT. A step arrives while this surface is on screen, or this
        // surface comes on screen holding a step it has not spoken. The second is not decoration:
        // a browser hand-back re-presents a panel the system had taken off screen, and the failure
        // it hands back is the announcement in this flow a user can least afford to miss.
        // `spoken` makes whichever fires first the only one that speaks.
        .onChange(of: addFlow.activeFlow, initial: true) { _, _ in
            announceArrivalIfNeeded()
        }
        .onChange(of: surfaceIsOnScreen) { _, _ in
            announceArrivalIfNeeded()
        }
    }

    /// Says where the user now is, once per arrival.
    ///
    /// Focus is not moved, and the reason is not caution. Every destination is worse than the one
    /// the user is on:
    ///
    ///   * The progress step's only control is **Cancel** — the one thing they must not press.
    ///   * A heading is not a control, so a user put there has to navigate off it before they can
    ///     press anything, and every step already carries `.isHeader`, which is the rotor route to
    ///     the same place at the moment they want it rather than at the moment we chose.
    ///   * The step a user is most often moved through is `.starting`, which is replaced again a
    ///     second later. Focus placed there is yanked twice for one sign-in.
    ///   * Worst: `.waitingInBrowser` arrives as the browser takes the foreground. Moving
    ///     assistive focus then would pull the user's VoiceOver cursor out of the sign-in page this
    ///     app just sent them to.
    ///
    /// So the sentence is announced, the layout change says the elements under them are new, and
    /// where they go next stays theirs.
    private func announceArrivalIfNeeded() {
        let arrival = spoken.sentence(at: addFlow.activeFlow, onScreen: surfaceIsOnScreen) {
            addFlowArrivalAnnouncement($0, provider: flowProvider, now: ContinuousClock.now)
        }
        guard let arrival else { return }

        AccessibilityAnnouncer.layoutChanged()
        AccessibilityAnnouncer.announce(arrival)
    }

    @ViewBuilder private func phaseView(_ phase: AccountFlowPhase) -> some View {
        switch phase {
        case .naming:
            NameProviderStep(
                name: $name,
                provider: $selectedProvider,
                refusalReason: addFlow.addFlowRefusal.map(addFlowRefusalReason),
                // `submitAdd` answers, and the answer is spoken at the moment of the press. The
                // caption beside this button is drawn from `addFlowRefusal`, and a caption on
                // its own leaves a VoiceOver user pressing Continue, hearing nothing, and going
                // exploring to learn that anything happened at all.
                //
                // A refusal leaves the phase at `.naming`, so the arrival funnel above stays
                // quiet and this is the only sentence the press produces. An ACCEPTED Continue
                // answers nil here and moves the phase, and the funnel speaks instead. Either
                // way the press produces exactly one announcement.
                continueAction: {
                    recordAddSubmissionAnswer(
                        addFlow.submitAdd(
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            provider: selectedProvider
                        )
                    )
                },
                cancel: { addFlow.cancelActiveFlow() }
            )

        case .starting, .exchanging:
            AuthProgressStep(
                phase: phase,
                provider: flowProvider,
                cancel: { addFlow.cancelActiveFlow() }
            )

        case .storing:
            AuthProgressStep(
                phase: phase,
                provider: flowProvider,
                cancel: nil
            )

        case .waitingInBrowser(let authorizationURL):
            BrowserStep(
                authorizationURL: authorizationURL,
                reopen: { addFlow.reopenAuthorizationBrowser() },
                cancel: { addFlow.cancelActiveFlow() }
            )

        case .awaitingDeviceCode(let userCode, let verificationURL, let expiresAt):
            DeviceCodeStep(
                userCode: userCode,
                verificationURL: verificationURL,
                expiresAt: expiresAt,
                providerName: flowProvider.name,
                requestNewCode: { addFlow.requestNewDeviceCode() },
                cancel: { addFlow.cancelActiveFlow() }
            )

        case .failed(let failure):
            AuthFailureStep(
                failure: failure,
                provider: flowProvider,
                retry: { addFlow.retryActiveFlow() },
                requestNewDeviceCode: { addFlow.requestNewDeviceCode() },
                addAccount: {
                    // The other account is one of the same provider.
                    selectedProvider = flowProvider
                    addFlow.acknowledgeFailure()
                    addFlow.beginAddFlow()
                },
                dismiss: { addFlow.acknowledgeFailure() }
            )
        }
    }

    private var flowProvider: Provider {
        addFlow.activeFlowProvider ?? selectedProvider
    }
}
