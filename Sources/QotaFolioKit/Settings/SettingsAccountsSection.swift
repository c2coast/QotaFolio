import Kit
import SwiftUI

public struct SettingsAccountsSection: View {
    private let catalog: any AccountCataloging
    private let addFlow: any AddFlowPresenting
    private let visibility: any AccountVisibilityControlling

    /// The account a rename is being typed for, and the name so far.
    @State private var renaming: Account?
    @State private var renameDraft = ""
    /// Whether the removal prompt is shown.
    @State private var confirmingRemoval = false
    /// The account the removal prompt last asked about. It outlives the answer, so the prompt
    /// keeps its title while it closes.
    @State private var removing: Account?
    /// The last rename, sign-in or removal that did nothing, and why, said in the row that was pressed until the next one
    /// that does something, or until the person leaves the tab.
    @State private var refusal: Refusal?

    private struct Refusal {
        let account: AccountID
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
            } footer: {
                // An account that is being added already holds its place, so the count is full before the list is.
                if addFlow.activeFlow == nil, let reason = accountLimitReason(catalog) {
                    Text(reason)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier(SettingsAXIdentifiers.accountsFull)
                }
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
                VStack(alignment: .leading, spacing: 4) {
                    Text("Accounts")
                    // Above the rows, where a person with twenty of them sees what their order decides.
                    Text("This order is the panel's and the menu bar's, which draws a battery for the first \(Strip.most) visible accounts.")
                        .font(.subheadline)
                        .fontWeight(.regular)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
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
            TextField(SignInWords.accountName, text: $renameDraft)
            Button("Save") {
                rename(account, to: renameDraft)
            }
            Button("Cancel", role: .cancel) {}
        } message: { account in
            Text(verbatim: "Your name for this \(account.provider.name) account, as the panel and the menu bar say it.")
        }
        .confirmationDialog(
            removing.map(AccountActionWords.removalQuestion) ?? "",
            isPresented: $confirmingRemoval,
            titleVisibility: .visible,
            presenting: removing
        ) { account in
            Button("Remove Account", role: .destructive) {
                remove(account)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(AccountActionWords.removalPromise)
        }
        .onDisappear { refusal = nil }
    }

    private func accountRow(_ account: Account, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            controls(account, index: index)
            if let refusal, refusal.account == account.id {
                RefusalCaption(reason: refusal.reason)
                    .accessibilityIdentifier(SettingsAXIdentifiers.accountRefusal(account.id))
            }
        }
    }

    private func controls(_ account: Account, index: Int) -> some View {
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
                Text(account.provider.name)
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
                .disabled(addFlow.activeFlow != nil)
                Divider()
                Button("Move to Top") {
                    move(account, from: index, toGap: 0)
                }
                .disabled(index == 0)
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
            .help("Rename, reconnect, move to top, remove")
            .accessibilityLabel(Text(verbatim: "More actions for \(account.name)"))
            .accessibilityIdentifier(SettingsAXIdentifiers.accountActions(account.id))

            Toggle("Show", isOn: Binding(
                get: { visibility.isVisible(account.id) },
                set: { visibility.setVisible($0, for: account.id) }
            ))
                .toggleStyle(.switch)
                .labelsHidden()
                .disabled(hideRefusal != nil)
                .help(hideRefusal.map(accountVisibilityRefusalReason) ?? "")
                .accessibilityLabel(Text(verbatim: "Show \(account.name)"))
                .accessibilityHint(hideRefusal.map(accountVisibilityRefusalReason) ?? "")

            Button {
                move(account, from: index, toGap: index - 1)
            } label: {
                Image(systemName: "arrow.up")
            }
            .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
            .disabled(index == 0 || catalog.loadState == .unreadable)
            .help("Move Up")
            .accessibilityLabel(Text(verbatim: "Move \(account.name) up"))

            Button {
                move(account, from: index, toGap: index + 2)
            } label: {
                Image(systemName: "arrow.down")
            }
            .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
            .disabled(index == catalog.accounts.count - 1 || catalog.loadState == .unreadable)
            .help("Move Down")
            .accessibilityLabel(Text(verbatim: "Move \(account.name) down"))
        }
    }

    /// Reading this inside `body` is what makes the switches redraw the moment the count of
    /// visible accounts changes — hiding the second-to-last one dims the last one immediately.
    private var visibleAccountIDs: Set<AccountID> {
        Set(catalog.accounts.map(\.id).filter { visibility.isVisible($0) })
    }

    private var addBlocked: Bool {
        addFlow.activeFlow != nil
            || accountLimitReason(catalog) != nil
            || catalog.loadState == .unreadable
    }

    /// Renames, then reads the catalog back: a rename the catalog declined is said, not assumed.
    private func rename(_ account: Account, to name: String) {
        let requested = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requested.isEmpty, requested != account.name else { return }
        catalog.rename(account.id, to: requested)
        let applied = catalog.accounts.contains { $0.id == account.id && $0.name == requested }
        if applied {
            refusal = nil
            AccessibilityAnnouncer.announce("Renamed to \(requested)")
        } else {
            answer(account, accountRenameRefusalReason(catalog.loadState == .unreadable ? .accountListUnreadable : .renameWasNotApplied))
        }
    }

    private func reconnect(_ account: Account) {
        answer(account, addFlow.beginReauth(account.id).map(accountReconnectRefusalReason))
    }

    private func remove(_ account: Account) {
        answer(account, addFlow.removeAccount(account.id).map(accountRemovalRefusalReason))
    }

    /// Keeps why a press did nothing for the row to say, and says it to VoiceOver, or clears an earlier one after a press
    /// that did something.
    private func answer(_ account: Account, _ reason: String?) {
        refusal = reason.map { Refusal(account: account.id, reason: $0) }
        if let reason { AccessibilityAnnouncer.announce(reason) }
    }

    private func move(_ account: Account, from index: Int, toGap gap: Int) {
        let current = catalog.accounts.map(\.id)
        let next = reorderedIDs(current, moving: account.id, toGap: gap)
        guard next != current else { return }

        catalog.reorder(next)

        AccessibilityAnnouncer.announce(
            "Moved \(account.name) to position \(((next.firstIndex(of: account.id) ?? index) + 1).formatted()) of \(next.count.formatted())"
        )
    }

}
