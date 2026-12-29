import SwiftUI
import struct Kit.Provider
import QotaFolioCore

/// Why a visibility change was refused.
///
/// One case, because there is one rule. The type exists so that a refusal is a value the caller
/// has to read: answered with a bare `return`, the switch bound to the rule reads the unchanged
/// value back and animates itself on again, so the user sees a rejection they cannot read.
public nonisolated enum AccountVisibilityRefusal: Equatable, Sendable {
    /// Hiding this account would leave the panel and the status strip with nothing to show.
    case lastVisibleAccount
}

/// The sentence a user reads when a visibility change is refused.
///
/// One sentence, one call site. It is the tooltip on the dimmed switch and the hint VoiceOver
/// speaks, so a user who reaches the control by pointer or by keyboard is told the same thing.
public nonisolated func accountVisibilityRefusalReason(
    _ refusal: AccountVisibilityRefusal
) -> String {
    switch refusal {
    case .lastVisibleAccount:
        "This is the only visible account. Show another account first, then hide this one."
    }
}

/// The one place the rule "one account always stays visible" is decided.
///
/// Settings asks before it draws, so the switch on the last visible account arrives dimmed and
/// carrying its reason and the user never meets a bounce-back. The visibility controller asks
/// again before it writes, so a caller that drew no switch is refused the same way and told why.
public nonisolated func accountVisibilityRefusal(
    hiding accountID: AccountID,
    visibleAccountIDs: Set<AccountID>
) -> AccountVisibilityRefusal? {
    // An account that is already hidden has nothing to refuse: hiding it changes nothing.
    guard visibleAccountIDs.contains(accountID) else { return nil }
    return visibleAccountIDs.count > 1 ? nil : .lastVisibleAccount
}

public struct SettingsAccountsSection: View {
    private let catalog: any AccountCataloging
    private let addFlow: any AddFlowPresenting
    private let visibility: any AccountVisibilityControlling

    /// The account a rename is being typed for, and the name so far.
    @State private var renaming: AccountConfig?
    @State private var renameDraft = ""
    /// Whether the removal prompt is shown.
    @State private var confirmingRemoval = false
    /// The account the removal prompt last asked about. It outlives the answer, so the prompt
    /// keeps its title while it closes.
    @State private var removing: AccountConfig?
    /// The last rename, sign-in or removal that did nothing. An alert says it, because the row that was pressed can be
    /// twenty rows from any one place. It outlives the answer, as `removing` does.
    @State private var refusal: Refusal?
    @State private var showingRefusal = false

    private struct Refusal {
        let account: String
        let reason: String
    }

    public init(
        catalog: any AccountCataloging,
        addFlow: any AddFlowPresenting,
        visibility: any AccountVisibilityControlling
    ) {
        self.catalog = catalog
        self.addFlow = addFlow
        self.visibility = visibility
    }

    public var body: some View {
        Form {
            Section {
                Button {
                    addFlow.beginAddFlow()
                } label: {
                    Label("Add Account…", systemImage: "plus")
                }
                .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                .disabled(addBlocked)
                .help(accountLimitReason(catalog) ?? "")
                .accessibilityHint(accountLimitReason(catalog) ?? "")
                .accessibilityIdentifier(AXIdentifiers.settingsAccountsAdd)
            }

            Section {
                if catalog.accounts.isEmpty {
                    Text("No accounts are configured.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(catalog.accounts.enumerated()), id: \.element.id) { index, account in
                        accountRow(account, index: index)
                    }
                }
            } header: {
                Text("Accounts")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("This order is the panel's and the menu bar's, which draws a battery for the first \(spelledOut(Strip.most)) visible accounts.")
                    Text("Hidden accounts stay connected, but do not appear in the panel, in the menu bar's batteries or in the usage that qota prints.")
                    Text("One account always stays visible.")
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .alert(
            "Rename Account",
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
            presenting: renaming
        ) { account in
            TextField("Account name", text: $renameDraft)
            Button("Save") {
                rename(account, to: renameDraft)
            }
            Button("Cancel", role: .cancel) {}
        } message: { account in
            Text(verbatim: "Your name for this \(Provider(account.provider).name) account, as the panel and the menu bar say it.")
        }
        .confirmationDialog(
            removing.map(RemoveConfirmation.question) ?? "",
            isPresented: $confirmingRemoval,
            titleVisibility: .visible,
            presenting: removing
        ) { account in
            Button("Remove Account", role: .destructive) {
                remove(account)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(RemoveConfirmation.promise)
        }
        .alert(
            refusal.map { "Nothing changed for “\($0.account)”" } ?? "",
            isPresented: $showingRefusal,
            presenting: refusal
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { refusal in
            Text(refusal.reason)
        }
    }

    private func accountRow(_ account: AccountConfig, index: Int) -> some View {
        let hideRefusal = accountVisibilityRefusal(
            hiding: account.id,
            visibleAccountIDs: visibleAccountIDs
        )

        return HStack(spacing: 12) {
            ProviderMark(provider: account.provider)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(account.name)
                    .font(.body.weight(.semibold))
                Text(Provider(account.provider).name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Menu {
                Button("Rename…") {
                    renameDraft = account.name
                    renaming = account
                }
                Button("Reconnect…") {
                    reconnect(account)
                }
                .disabled(renderableFlow(addFlow.activeFlow) != nil)
                Divider()
                Button("Remove Account", role: .destructive) {
                    removing = account
                    confirmingRemoval = true
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
            .disabled(catalog.loadState == .unreadable)
            .help("Rename, reconnect, remove")
            .accessibilityLabel(Text(verbatim: "More actions for \(account.name)"))
            .accessibilityIdentifier(SettingsAXIdentifiers.accountActions(account.id))

            Toggle("Show", isOn: visibility.visibilityBinding(for: account.id))
                .toggleStyle(.switch)
                .labelsHidden()
                .disabled(hideRefusal != nil)
                .help(hideRefusal.map(accountVisibilityRefusalReason) ?? "")
                .accessibilityLabel("Show account")
                .accessibilityHint(hideRefusal.map(accountVisibilityRefusalReason) ?? "")

            Button {
                move(account, from: index, toGap: index - 1)
            } label: {
                Image(systemName: "arrow.up")
            }
            .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
            .disabled(index == 0 || catalog.loadState == .unreadable)
            .help("Move Up")

            Button {
                move(account, from: index, toGap: index + 2)
            } label: {
                Image(systemName: "arrow.down")
            }
            .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
            .disabled(index == catalog.accounts.count - 1 || catalog.loadState == .unreadable)
            .help("Move Down")
        }
    }

    /// Reading this inside `body` is what makes the switches redraw the moment the count of
    /// visible accounts changes — hiding the second-to-last one dims the last one immediately.
    private var visibleAccountIDs: Set<AccountID> {
        Set(catalog.accounts.map(\.id).filter { visibility.isVisible($0) })
    }

    private var addBlocked: Bool {
        renderableFlow(addFlow.activeFlow) != nil
            || accountLimitReason(catalog) != nil
            || catalog.loadState == .unreadable
    }

    /// Renames, then reads the catalog back: a rename the catalog declined is said, not assumed.
    private func rename(_ account: AccountConfig, to name: String) {
        let requested = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requested.isEmpty, requested != account.name else { return }
        catalog.rename(account.id, to: requested)
        let applied = catalog.accounts.contains { $0.id == account.id && $0.name == requested }
        if applied {
            AccessibilityAnnouncer.announce("Renamed to \(requested)")
        } else {
            refuse(account, accountRenameRefusalReason(catalog.loadState == .unreadable ? .accountListUnreadable : .renameWasNotApplied))
        }
    }

    private func reconnect(_ account: AccountConfig) {
        if let refused = addFlow.beginReauth(account.id) { refuse(account, accountReconnectRefusalReason(refused)) }
    }

    private func remove(_ account: AccountConfig) {
        if let refused = addFlow.removeAccount(account.id) { refuse(account, accountRemovalRefusalReason(refused)) }
    }

    /// Says why a press did nothing. VoiceOver reads the alert as it opens, so nothing else announces it.
    private func refuse(_ account: AccountConfig, _ reason: String) {
        refusal = Refusal(account: account.name, reason: reason)
        showingRefusal = true
    }

    private func move(_ account: AccountConfig, from index: Int, toGap gap: Int) {
        let current = catalog.accounts.map(\.id)
        let next = reorderedIDs(current, moving: account.id, toGap: gap)
        guard next != current else { return }

        catalog.reorder(next)

        AccessibilityAnnouncer.announce(
            "Moved \(account.name) to position \(((next.firstIndex(of: account.id) ?? index) + 1).formatted()) of \(next.count.formatted())"
        )
    }

}
