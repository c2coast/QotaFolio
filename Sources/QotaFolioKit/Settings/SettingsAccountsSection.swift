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
    /// Why the last rename, sign-in or removal did nothing, said in the row that was pressed.
    @State private var answer = AccountRowAnswer()

    public init(
        catalog: any AccountCataloging,
        addFlow: any AddFlowPresenting,
        visibility: any AccountVisibilityControlling
    ) {
        self.catalog = catalog
        self.addFlow = addFlow
        self.visibility = visibility
    }

    private var presses: AccountPresses {
        AccountPresses(list: catalog, signIns: addFlow, visibility: visibility)
    }

    public var body: some View {
        let adding = presses.adding
        Form {
            Section {
                Button {
                    presses.add()
                } label: {
                    Label(AccountActionWords.add, systemImage: "plus")
                }
                .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                .disabled(!adding.mayBegin)
                .help(adding.fullListReason ?? "")
                .accessibilityHint(adding.fullListReason ?? "")
                .accessibilityIdentifier(AXIdentifiers.settingsAccountsAdd)
            } footer: {
                // An account that is being added already holds its place, so the count is full before the list is.
                if addFlow.activeFlow == nil, let reason = adding.fullListReason {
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
            AccountActionWords.Settings.rename,
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
            presenting: renaming
        ) { account in
            TextField(SignInWords.accountName, text: $renameDraft)
            Button("Save") {
                say(answer.renamed(presses.rename(account.id, from: account.name, to: renameDraft), for: account.id))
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
            Button(AccountActionWords.Settings.remove, role: .destructive) {
                say(answer.answered(presses.remove(account.id), for: account.id))
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(AccountActionWords.removalPromise)
        }
        .onDisappear { answer.clear() }
    }

    private func accountRow(_ account: Account, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            controls(account, index: index)
            if let reason = answer.refusalReason(for: account.id) {
                RefusalCaption(reason: reason)
                    .accessibilityIdentifier(SettingsAXIdentifiers.accountRefusal(account.id))
            }
        }
    }

    private func controls(_ account: Account, index: Int) -> some View {
        let items = presses.items(at: index, of: catalog.accounts.count)
        // Read as the row is drawn, so that hiding the second-to-last visible account dims the last one's switch at once.
        let hidingRefusal = presses.hidingRefusal(of: account.id)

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
                AccountMenuItems(groups: items.settingsMenu) { press($0, on: account) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
            .disabled(items.listIsUnreadable)
            .help(AccountActionWords.Settings.moreActions)
            .accessibilityLabel(Text(verbatim: AccountActionWords.moreActions(for: account.name)))
            .accessibilityIdentifier(SettingsAXIdentifiers.accountActions(account.id))

            Toggle("Show", isOn: Binding(
                get: { visibility.isVisible(account.id) },
                // The switch that would be refused is dimmed, and its tip and its hint are the reason.
                set: { _ = presses.setShown($0, account.id) }
            ))
                .toggleStyle(.switch)
                .labelsHidden()
                .disabled(hidingRefusal != nil)
                .help(hidingRefusal ?? "")
                .accessibilityLabel(Text(verbatim: "Show \(account.name)"))
                .accessibilityHint(hidingRefusal ?? "")

            arrow(items[.moveUp], of: account, spoken: "Move \(account.name) up")
            arrow(items[.moveDown], of: account, spoken: "Move \(account.name) down")
        }
    }

    private func arrow(_ item: AccountItem, of account: Account, spoken: String) -> some View {
        Button {
            press(item.action, on: account)
        } label: {
            item.symbol.map(Image.init(systemName:))
        }
        .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
        .disabled(!item.mayBePressed)
        .help(item.title)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    /// Does what an item of the row says. Settings asks before a rename and a removal, in a dialog.
    private func press(_ action: AccountItem.Action, on account: Account) {
        switch action {
        case .rename:
            renameDraft = account.name
            renaming = account
        case .reconnect:
            say(answer.answered(presses.reconnect(account.id), for: account.id))
        case .moveToTop: move(account, .toTop)
        case .moveUp: move(account, .up)
        case .moveDown: move(account, .down)
        case .remove:
            removing = account
            confirmingRemoval = true
        }
    }

    /// Moves the account among all of them, the hidden ones too, because this tab shows them all.
    private func move(_ account: Account, _ way: AccountWay) {
        guard let move = presses.move(account.id, way, among: catalog.accounts.map(\.id)) else { return }
        presses.write(move)
        say(AccountActionWords.moved(account.name, move))
    }

    private func say(_ sentence: String?) {
        if let sentence { AccessibilityAnnouncer.announce(sentence) }
    }
}
