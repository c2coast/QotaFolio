import SwiftUI
import struct Kit.Provider
import QotaFolioCore

/// Why the naming step is back on screen, in the words a user reads and VoiceOver speaks.
public nonisolated func addFlowRefusalReason(_ refusal: AddFlowRefusal) -> String {
    switch refusal {
    case .accountLimitReached:
        "QotaFolio holds \(qotaFolioMaximumAccounts) accounts. Remove one before you add another."
    case .accountChangesAreClosed:
        "This account was not added. QotaFolio is finishing quitting, and nothing is being deleted."
    case .accountListUnreadable:
        "QotaFolio cannot read your account list right now. This account was not added."
    case .accountCouldNotBeReserved:
        "QotaFolio could not start adding this account. Press Continue again in a moment."
    }
}

/// Why no account can be added while the list is full, or nil while it has room. The two Add buttons, the panel's `+`
/// and Settings', are dimmed by it and say it in their help, and Settings says it under its button too.
@MainActor func accountLimitReason(_ catalog: any AccountCataloging) -> String? {
    let held = occupancy(accountCount: catalog.accounts.count, pendingReservationCount: catalog.pendingReservationCount)
    return held >= qotaFolioMaximumAccounts ? addFlowRefusalReason(.accountLimitReached) : nil
}

/// Records the answer a Continue on the naming step produced, and says it out loud.
///
/// The caption the step draws comes from `AddFlowPresenting.addFlowRefusal`, which the presenter
/// set as it answered. This is the announcement, and it is made from the answer to THIS press.
/// Reading the observable back instead would announce whatever happens to be in it — including a
/// refusal an earlier press left behind on a path that returns before the observable is cleared.
/// One press, one announcement, never zero and never stale.
///
/// A refused Continue leaves the naming step exactly where it was, with the typed name still in
/// the field and VoiceOver still on the button. So the sentence is spoken and the button carries
/// it as its hint; focus is not moved. The only place to move it to is the caption, which is not
/// a control, and a user who is put down somewhere they did not ask to be has to find their way
/// back before they can press anything at all.
@MainActor public func recordAddSubmissionAnswer(_ refusal: AddFlowRefusal?) {
    guard let refusal else { return }
    AccessibilityAnnouncer.announce(addFlowRefusalReason(refusal))
}

public struct NameProviderStep: View {
    @Binding public var name: String
    @Binding public var provider: AccountProvider
    /// Why the last Continue did not start a flow, or nil.
    ///
    /// The cap on accounts unpicks the chosen provider and puts this step back on screen, so
    /// without a reason a user who pressed Continue watches their own form return with nothing
    /// said and no next step to take.
    public let refusalReason: String?
    public let continueAction: () -> Void
    public let cancel: () -> Void

    @FocusState private var nameFocused: Bool

    /// The step's heading, which VoiceOver also speaks when the step arrives.
    nonisolated static let heading = "Add an account"

    public init(
        name: Binding<String>,
        provider: Binding<AccountProvider>,
        refusalReason: String?,
        continueAction: @escaping () -> Void,
        cancel: @escaping () -> Void
    ) {
        self._name = name
        self._provider = provider
        self.refusalReason = refusalReason
        self.continueAction = continueAction
        self.cancel = cancel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(Self.heading)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(AXIdentifiers.authHeading)

            TextField("Account name", text: $name, prompt: Text("For example, Personal or Work"))
                .textFieldStyle(.roundedBorder)
                .focused($nameFocused)
                .accessibilityIdentifier(AXIdentifiers.authNameField)

            Picker("Provider", selection: $provider) {
                ForEach(AccountProvider.allCases, id: \.self) { provider in
                    providerChoice(provider)
                        .tag(provider)
                }
            }
            .pickerStyle(.radioGroup)
            .accessibilityIdentifier(AXIdentifiers.authProvider)

            PreConnectDisclosure()

            // The slot is always here, whether or not it has anything to say: a caption that
            // appeared out of nothing would move the button under it and grow the glass around it,
            // for a sentence the person has already read.
            Label(refusalReason ?? " ", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(refusalReason == nil ? 0 : 1)
                .accessibilityHidden(refusalReason == nil)
                .accessibilityIdentifier(AXIdentifiers.authError)

            HStack {
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                    .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                    .accessibilityIdentifier(AXIdentifiers.authCancel)

                Spacer()

                Button("Continue", action: continueAction)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                    .disabled(trimmedName.isEmpty)
                    // The sentence, on the element VoiceOver is still focused on after the press.
                    // The announcement is heard once, at the moment of the press; this is how the
                    // user hears it again without going looking for the caption.
                    .help(refusalReason ?? "")
                    .accessibilityHint(refusalReason ?? "")
                    .accessibilityIdentifier(AXIdentifiers.authContinue)
            }
        }
        .onAppear { nameFocused = true }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The provider's own mark beside its name, the way the cards carry it.
    private func providerChoice(_ provider: AccountProvider) -> some View {
        HStack(spacing: 8) {
            ProviderMark(provider: provider)
                .frame(width: 18, height: 18)
            Text(Provider(provider).name)
        }
        .frame(minHeight: 24)
    }
}
