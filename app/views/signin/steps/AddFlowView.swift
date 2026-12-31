import Kit
import SwiftUI

/// A sign-in as a person sees it: the step it is at, on a plate of its own, in the panel or in the sheet on Settings. Each of
/// the two makes a view of its own, and the view goes when the sign-in ends.
///
/// It holds what the steps share and what outlives one of them: the name he types and the provider he chooses, so that a
/// refusal or a failed attempt does not cost him either, and the sentence that was spoken last.
struct AddFlowView: View {
    let addFlow: any AddFlowPresenting

    @State private var name = ""
    @State private var selectedProvider: Provider = Provider.all[0]
    /// What this view has said of the sign-in. The triggers below can all fire for one arrival, and it is said once: a failure
    /// when this surface has the keyboard, and any other step as it arrives.
    @State private var spoken = SpokenArrival()
    @Environment(\.surfaceIsOnScreen) private var surfaceIsOnScreen
    /// Whether this surface's window has the keyboard. SwiftUI calls the key window's views active, and the panel can be the
    /// key window while another app is the active one.
    @Environment(\.appearsActive) private var hasKeyboard
    @Environment(\.heardStep) private var heardStep

    init(addFlow: any AddFlowPresenting) { self.addFlow = addFlow }

    var body: some View {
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
        // Three triggers, one announcement. A step arrives while this surface is on screen, or this surface comes on screen
        // holding a step it has not spoken: a browser that hands back opens a panel that was away, and the failure it hands
        // back is the sentence a person can least afford to miss. Or he comes back to a surface that stood open behind his
        // work, where a sign-in failed. `spoken` says which of them speaks.
        .onChange(of: addFlow.activeFlow, initial: true) { _, _ in
            announceArrivalIfNeeded()
        }
        .onChange(of: surfaceIsOnScreen) { _, _ in
            announceArrivalIfNeeded()
        }
        .onChange(of: hasKeyboard) { _, _ in
            announceArrivalIfNeeded()
        }
    }

    /// Says where the person now is, once for each arrival. A failure waits until he is here to hear it (`SpokenArrival`).
    /// Every step's sentence is said here and none by the step itself: a step's `onAppear` would miss a second failure, which
    /// the same view draws, and would repeat one he has heard when the view appears again.
    ///
    /// The focus of VoiceOver is not moved, because every place to move it to is worse than the one he is on:
    ///
    ///   * A progress step's one control is Cancel, the one thing he must not press.
    ///   * A heading is no control. Each step's heading is marked as one, so he finds it by the rotor when he wants it.
    ///   * The starting step is replaced a second later, so the focus would be pulled away twice for one sign-in.
    ///   * The browser's step arrives as the browser comes to the front, and moving the focus then would pull him out of the
    ///     page that QotaFolio has just sent him to.
    private func announceArrivalIfNeeded() {
        let arrival = spoken.sentence(at: addFlow.activeFlow, onScreen: surfaceIsOnScreen, hasKeyboard: hasKeyboard) {
            addFlowArrivalAnnouncement($0, provider: flowProvider, now: ContinuousClock.now)
        }
        heardStep?.step = spoken.heard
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
                continueAction: submit,
                cancel: { addFlow.cancelActiveFlow() }
            )

        case .starting, .exchanging:
            AuthProgressStep(
                providerName: flowProvider.name,
                sentence: phase == .starting ? SignInWords.starting : "Finishing sign-in…",
                cancel: { addFlow.cancelActiveFlow() }
            )

        case .storing:
            AuthProgressStep(providerName: flowProvider.name, sentence: "Saving sign-in…", cancel: nil)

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

    /// Continue. A refusal leaves the naming step where it was, with the name in its field and VoiceOver on the button, so
    /// no arrival is said, and the reason is said here, at the press. The button carries it as its hint too. A Continue that
    /// is accepted says nothing here, and the step it brings is said as it arrives.
    ///
    /// What is said is the answer to this press, and not `addFlowRefusal`, which the step draws and which may still hold what
    /// an earlier press was told.
    private func submit() {
        guard let refusal = addFlow.submitAdd(name: name, provider: selectedProvider) else { return }
        AccessibilityAnnouncer.announce(addFlowRefusalReason(refusal))
    }

    private var flowProvider: Provider {
        addFlow.activeFlowProvider ?? selectedProvider
    }
}
