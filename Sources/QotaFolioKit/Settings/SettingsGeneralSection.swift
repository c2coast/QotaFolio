import Panes
import SwiftUI
import QotaFolioCore

public struct SettingsGeneralSection: View {
    private let launchAtLogin: any LoginAtStartupControlling
    private let uninstall: any UninstallPresenting
    private let panelShortcut: GlobalShortcutStore
    private let appearance: AppearancePreferences
    private let stripShows: StripPreferences
    private let deck: DeckSwitch

    @State private var showsConfirmation = false
    @State private var copiedTerminalPath = false
    @State private var readsPanes = PaneAccess.isAllowed
    @Environment(\.openURL) private var openURL

    public init(
        launchAtLogin: any LoginAtStartupControlling,
        uninstall: any UninstallPresenting,
        panelShortcut: GlobalShortcutStore,
        appearance: AppearancePreferences,
        stripShows: StripPreferences,
        deck: DeckSwitch
    ) {
        self.launchAtLogin = launchAtLogin
        self.uninstall = uninstall
        self.panelShortcut = panelShortcut
        self.appearance = appearance
        self.stripShows = stripShows
        self.deck = deck
    }

    /// The ask to read iTerm2's panes: a button that brings up the system's own question, the word that the app is
    /// allowed once it is, and the pane of System Settings for this macOS, which a second button opens. Nothing here
    /// asks by itself, and the row looks at the answer once a second while it is on screen. A build that `Asker`
    /// refuses never asks, so no switch can allow it: its row says so and offers no button.
    private var paneAccessRow: some View {
        let settings = AccessSettings.current
        let mayAsk = PaneAccess.mayAsk
        return VStack(alignment: .leading, spacing: 6) {
            LabeledContent {
                if readsPanes {
                    Label("Allowed", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                } else if !mayAsk {
                    Text("Not in this build")
                        .foregroundStyle(.secondary)
                } else {
                    Button("Allow…") {
                        PaneAccess.ask()
                        readsPanes = PaneAccess.isAllowed
                    }
                }
            } label: {
                Text("Place the Deck on the agents' rows")
                Text("The Deck then sits over each agent's time and tokens, in the pane it runs in. For that, QotaFolio reads the text that iTerm2's panes show, and stores none of it.")
            }
            .accessibilityIdentifier(SettingsAXIdentifiers.deckPanes)

            if !mayAsk {
                Text("This build is not the signed release, so it never reads iTerm2's panes. The Deck sits over the window, not on the agents' rows.")
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: "The switch is in System Settings → Privacy & Security → \(settings.paneNames.joined(separator: " or ")).")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Open System Settings…") {
                        openURL(settings.address)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .task {
            while !Task.isCancelled {
                readsPanes = PaneAccess.isAllowed
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    public var body: some View {
        Group {
            switch uninstall.state {
            case .removing:
                UninstallRemoving()
            case .finished(let problems):
                UninstallFinished(problems: problems, uninstall: uninstall, openLoginItems: { launchAtLogin.openLoginItemsSettings() })
            case .idle, .confirmation:
                generalForm
            }
        }
        .onAppear { launchAtLogin.refresh() }
        .onChange(of: launchAtLogin.externalStatusChangeCount) { _, _ in
            // The registration changed in System Settings, with nobody touching this
            // control. VoiceOver announces the reconciled state because the toggle
            // moved on its own.
            announceReconciledLoginStatus()
        }
        .onChange(of: uninstall.state) { _, state in
            switch state {
            case .confirmation:
                showsConfirmation = true
            case .idle, .removing, .finished:
                showsConfirmation = false
            }
        }
        .sheet(isPresented: $showsConfirmation, onDismiss: {
            uninstall.cancelConfirmation()
        }) {
            UninstallConfirmation(uninstall: uninstall)
        }
    }

    private var generalForm: some View {
        Form {
            Section("Startup") {
                Toggle("Open QotaFolio at login", isOn: launchAtLogin.enabledBinding())
                    .accessibilityIdentifier(SettingsAXIdentifiers.launchAtLogin)

                if let failureMessage = launchAtLogin.failureMessage {
                    Text(failureMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("qotafolio.settings.launchAtLogin.failure")
                }

                if launchAtLogin.status == .requiresApproval {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("macOS needs your approval before QotaFolio can open at login.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button {
                            launchAtLogin.openLoginItemsSettings()
                        } label: {
                            Label("Open Login Items settings…", systemImage: "gearshape")
                        }
                        .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                        .accessibilityIdentifier("qotafolio.settings.launchAtLogin.openLoginItems")
                    }
                }
            }

            Section("Appearance") {
                Picker("QotaFolio's windows", selection: appearance.binding()) {
                    Text("System").tag(QotaFolioAppearance.system)
                    Text("Light").tag(QotaFolioAppearance.light)
                    Text("Dark").tag(QotaFolioAppearance.dark)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(SettingsAXIdentifiers.appearance)

                Text("The batteries stay with the menu bar, which has a light and a dark of its own.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Menu bar") {
                Picker("The menu-bar batteries", selection: stripShows.binding()) {
                    Text("This week").tag(StripShows.week)
                    Text("This session").tag(StripShows.session)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(SettingsAXIdentifiers.stripShows)

                Text("This week is what the week still holds. This session is what an open five-hour session still holds; an account with none shows its week.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Agents") {
                Toggle("Show the Deck over iTerm2", isOn: Binding(get: { deck.wanted }, set: { deck.wanted = $0 }))
                    .accessibilityIdentifier(SettingsAXIdentifiers.deck)

                Text("While Claude Code agents work, one card for each agent sits over the bottom of the iTerm2 window that runs them. This is the default for every session. Type /deck in a Claude Code session to turn its Deck off or on there.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                paneAccessRow
            }

            Section("Keyboard") {
                LabeledContent("Open the panel from anywhere") {
                    ShortcutRecorderView(store: panelShortcut)
                }
            }

            Section("Terminal") {
                LabeledContent("qota status") {
                    HStack(spacing: 8) {
                        Text(Self.qotaPath)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.head)
                            .textSelection(.enabled)
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(Self.qotaPath, forType: .string)
                            copiedTerminalPath = true
                        } label: {
                            Text(copiedTerminalPath ? "Copied" : "Copy")
                        }
                        .accessibilityIdentifier("qotafolio.settings.terminal.copy")
                    }
                }
                Text("Prints every visible account's current usage in Terminal.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Uninstall") {
                Button(role: .destructive) {
                    uninstall.requestConfirmation()
                    showsConfirmation = true
                } label: {
                    Label("Uninstall QotaFolio…", systemImage: "trash")
                }
                .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                .accessibilityIdentifier(AXIdentifiers.settingsUninstall)
            }
        }
        .formStyle(.grouped)
    }

    /// Where the command ships: inside this very app.
    static var qotaPath: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/qota").path
    }

    private func announceReconciledLoginStatus() {
        let message = switch launchAtLogin.status {
        case .enabled:
            "Open at login is on"
        case .disabled:
            "Open at login is off"
        case .requiresApproval:
            "Open at login needs your approval in System Settings"
        }
        AccessibilityAnnouncer.announce(message)
    }
}
