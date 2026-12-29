import SwiftUI
import QotaFolioCore

/// Settings → Alerts: whether the app may say anything at all, which accounts it may say it
/// about, and where the person stands with the system on notifications from this app.
///
/// Every alert is a sentence in a banner and nothing more: no button, no action, nothing to
/// press. The person reads it or does not.
public struct SettingsAlertsSection: View {
    private let catalog: any AccountCataloging
    private let preferences: AlertPreferences
    private let alerts: AlertDeliverer
    @Environment(\.openURL) private var openURL

    public init(catalog: any AccountCataloging, preferences: AlertPreferences, alerts: AlertDeliverer) {
        self.catalog = catalog
        self.preferences = preferences
        self.alerts = alerts
    }

    public var body: some View {
        Form {
            Section {
                Toggle("Show alerts", isOn: preferences.enabledBinding())
                    .accessibilityIdentifier(SettingsAXIdentifiers.alertsEnabled)
            } header: {
                Text("Alerts")
            } footer: {
                Text("An alert is one sentence in a notification: a limit you had spent is back, by its reset or by a banked reset. Nothing in it asks you to do anything.")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !catalog.accounts.isEmpty {
                Section {
                    ForEach(catalog.accounts) { account in
                        Toggle(isOn: preferences.enabledBinding(for: account.id)) {
                            HStack(spacing: 10) {
                                ProviderMark(provider: account.provider)
                                    .frame(width: 18, height: 18)
                                Text(account.name)
                            }
                        }
                        .disabled(!preferences.isEnabled)
                        .accessibilityLabel(Text(verbatim: "Alerts for \(account.name)"))
                    }
                } header: {
                    Text("Accounts")
                }
            }

            Section {
                Label {
                    Text(permissionSentence)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: permissionSymbol)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(SettingsAXIdentifiers.alertsPermission)

                if alerts.authorization == .denied {
                    Button {
                        openNotificationSettings()
                    } label: {
                        Label("Open Notification settings…", systemImage: "gearshape")
                    }
                    .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                }
            } header: {
                Text("Permission")
            }
        }
        .formStyle(.grouped)
        .task { await alerts.refreshAuthorization() }
    }

    private var permissionSentence: String {
        switch alerts.authorization {
        case .authorized:
            "macOS allows notifications from QotaFolio."
        case .denied:
            "Notifications from QotaFolio are turned off. Turn them on in System Settings → Notifications → QotaFolio."
        case .notDetermined:
            "macOS will ask for permission the first time an alert is due."
        case .unknown:
            "QotaFolio could not read the notification permission."
        }
    }

    private var permissionSymbol: String {
        switch alerts.authorization {
        case .authorized: "bell"
        case .denied: "bell.slash"
        case .notDetermined, .unknown: "bell.badge"
        }
    }

    private func openNotificationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else { return }
        openURL(url)
    }
}
