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
                    Label(
                        qfLocalized("settings.deck.panes.allowed", defaultValue: "Allowed", comment: "Shown when the app may read iTerm2's panes."),
                        systemImage: "checkmark.circle.fill"
                    )
                    .foregroundStyle(.secondary)
                } else if !mayAsk {
                    Text(qfLocalized("settings.deck.panes.never", defaultValue: "Not in this build", comment: "Shown in place of the Allow button in a build that is not the signed release, which never asks to read iTerm2's panes."))
                        .foregroundStyle(.secondary)
                } else {
                    Button(qfLocalized("settings.deck.panes.allow", defaultValue: "Allow…", comment: "Brings up the system's question to let the app read iTerm2's panes.")) {
                        PaneAccess.ask()
                        readsPanes = PaneAccess.isAllowed
                    }
                }
            } label: {
                Text(qfLocalized("settings.deck.panes", defaultValue: "Place the Deck on the agents' rows", comment: "The row that lets the app read iTerm2's panes, so the Deck sits over Claude Code's agent rows."))
                Text(qfLocalized(
                    "settings.deck.panes.hint",
                    defaultValue: "The Deck then sits over each agent's time and tokens, in the pane it runs in. For that, QotaFolio reads the text that iTerm2's panes show, and stores none of it.",
                    comment: "One line under the row that lets the app read iTerm2's panes, saying what it is for."
                ))
            }
            .accessibilityIdentifier(SettingsAXIdentifiers.deckPanes)

            if !mayAsk {
                Text(qfLocalized(
                    "settings.deck.panes.notRelease",
                    defaultValue: "This build is not the signed release, so it never reads iTerm2's panes. The Deck sits over the window, not on the agents' rows.",
                    comment: "Under the row that lets the app read iTerm2's panes, in a build that is not the signed release: why there is no button."
                ))
                .fixedSize(horizontal: false, vertical: true)
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(qfLocalized(
                        "settings.deck.panes.where",
                        defaultValue: "The switch is in System Settings → Privacy & Security → \(settings.paneNames.joined(separator: " or ")).",
                        comment: "Where the person allows the app to read iTerm2's panes. The argument is the name of the pane of System Settings, or two names joined by 'or'."
                    ))
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(qfLocalized("settings.deck.panes.open", defaultValue: "Open System Settings…", comment: "Opens System Settings at the pane where the app is allowed to read iTerm2's panes.")) {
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
            Section(
                qfLocalized("settings.general.startup", defaultValue: "Startup", comment: "Settings section for Launch at Login.")
            ) {
                Toggle(
                    qfLocalized("settings.general.launchAtLogin", defaultValue: "Open QotaFolio at login", comment: "Launch at Login preference."),
                    isOn: launchAtLogin.enabledBinding()
                )
                .accessibilityIdentifier(SettingsAXIdentifiers.launchAtLogin)

                if let failureMessage = launchAtLogin.failureMessage {
                    Text(failureMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("qotafolio.settings.launchAtLogin.failure")
                }

                if launchAtLogin.status == .requiresApproval {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(qfLocalized(
                            "settings.general.launchAtLogin.needsApproval",
                            defaultValue: "macOS needs your approval before QotaFolio can open at login.",
                            comment: "Launch at Login requires approval in System Settings."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        Button {
                            launchAtLogin.openLoginItemsSettings()
                        } label: {
                            Label(
                                qfLocalized("settings.general.openLoginItems", defaultValue: "Open Login Items settings…", comment: "Open the macOS Login Items settings pane."),
                                systemImage: "gearshape"
                            )
                        }
                        .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                        .accessibilityIdentifier("qotafolio.settings.launchAtLogin.openLoginItems")
                    }
                }
            }

            Section(
                qfLocalized("settings.general.appearance", defaultValue: "Appearance", comment: "Settings section for the light/dark choice.")
            ) {
                Picker(
                    qfLocalized("settings.appearance.label", defaultValue: "QotaFolio's windows", comment: "The appearance picker's row label. The choice covers the panel and the Settings window."),
                    selection: appearance.binding()
                ) {
                    Text(qfLocalized("settings.appearance.system", defaultValue: "System", comment: "Appearance choice: follow the Mac.")).tag(QotaFolioAppearance.system)
                    Text(qfLocalized("settings.appearance.light", defaultValue: "Light", comment: "Appearance choice: always light.")).tag(QotaFolioAppearance.light)
                    Text(qfLocalized("settings.appearance.dark", defaultValue: "Dark", comment: "Appearance choice: always dark.")).tag(QotaFolioAppearance.dark)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(SettingsAXIdentifiers.appearance)

                Text(qfLocalized(
                    "settings.appearance.hint",
                    defaultValue: "The batteries stay with the menu bar, which has a light and a dark of its own.",
                    comment: "One line under the appearance picker, saying why the menu-bar batteries do not follow this choice."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section(
                qfLocalized("settings.general.menuBar", defaultValue: "Menu bar", comment: "Settings section for what the menu-bar batteries are drawn to.")
            ) {
                Picker(
                    qfLocalized("settings.strip.label", defaultValue: "The menu-bar batteries", comment: "The row label for which quantity the menu-bar batteries are drawn to."),
                    selection: stripShows.binding()
                ) {
                    Text(qfLocalized("settings.strip.week", defaultValue: "This week", comment: "Battery quantity: what the week still holds.")).tag(StripShows.week)
                    Text(qfLocalized("settings.strip.session", defaultValue: "This session", comment: "Battery quantity: what this five-hour session still holds.")).tag(StripShows.session)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(SettingsAXIdentifiers.stripShows)

                Text(qfLocalized(
                    "settings.strip.hint",
                    defaultValue: "This week is what the week still holds. This session is what an open five-hour session still holds; an account with none shows its week.",
                    comment: "One line under the menu-bar battery picker, naming both quantities and what an account with no session shows."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section(
                qfLocalized("settings.general.agents", defaultValue: "Agents", comment: "Settings section for the Deck of Claude Code agents.")
            ) {
                Toggle(
                    qfLocalized("settings.deck.show", defaultValue: "Show the Deck over iTerm2", comment: "The switch for the Deck, a strip of cards for the Claude Code agents, drawn over the iTerm2 window that runs them."),
                    isOn: Binding(get: { deck.wanted }, set: { deck.wanted = $0 })
                )
                .accessibilityIdentifier(SettingsAXIdentifiers.deck)

                Text(qfLocalized(
                    "settings.deck.hint",
                    defaultValue: "While Claude Code agents work, one card for each agent sits over the bottom of the iTerm2 window that runs them.",
                    comment: "One line under the Deck's switch, saying what the Deck is and where it shows."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                paneAccessRow
            }

            Section(
                qfLocalized("settings.general.shortcut", defaultValue: "Keyboard", comment: "Settings section for the global panel shortcut.")
            ) {
                LabeledContent(
                    qfLocalized("settings.shortcut.label", defaultValue: "Open the panel from anywhere", comment: "The panel shortcut's row label.")
                ) {
                    ShortcutRecorderView(store: panelShortcut)
                }
            }

            Section(
                qfLocalized("settings.general.terminal", defaultValue: "Terminal", comment: "Settings section for the qota command.")
            ) {
                LabeledContent(
                    qfLocalized("settings.terminal.label", defaultValue: "qota status", comment: "The terminal command's row label — the command itself.")
                ) {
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
                            Text(copiedTerminalPath
                                ? qfLocalized("settings.terminal.copied", defaultValue: "Copied", comment: "Shown after the command's path was copied.")
                                : qfLocalized("settings.terminal.copy", defaultValue: "Copy", comment: "Copies the command's path."))
                        }
                        .accessibilityIdentifier("qotafolio.settings.terminal.copy")
                    }
                }
                Text(qfLocalized(
                    "settings.terminal.hint",
                    defaultValue: "Prints every account's current usage in Terminal. Add --json for scripts.",
                    comment: "One line under the terminal command's path."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section(
                qfLocalized("settings.general.uninstall", defaultValue: "Uninstall", comment: "Settings section for removing QotaFolio from this Mac.")
            ) {
                Button(role: .destructive) {
                    uninstall.requestConfirmation()
                    showsConfirmation = true
                } label: {
                    Label(
                        qfLocalized("settings.uninstall.entry", defaultValue: "Uninstall QotaFolio…", comment: "Open the confirmation that removes QotaFolio and everything it put on this Mac."),
                        systemImage: "trash"
                    )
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
            qfLocalized(
                "announce.launchAtLogin.enabled",
                defaultValue: "Open at login is on",
                comment: "VoiceOver announcement after the app reconciles an Open-at-Login approval made in System Settings."
            )
        case .disabled:
            qfLocalized(
                "announce.launchAtLogin.disabled",
                defaultValue: "Open at login is off",
                comment: "VoiceOver announcement after the app reconciles an Open-at-Login removal made in System Settings."
            )
        case .requiresApproval:
            qfLocalized(
                "announce.launchAtLogin.needsApproval",
                defaultValue: "Open at login needs your approval in System Settings",
                comment: "VoiceOver announcement after the app reconciles an Open-at-Login registration that is still waiting for approval."
            )
        }
        AccessibilityAnnouncer.announce(message)
    }
}
