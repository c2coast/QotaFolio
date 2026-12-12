import SwiftUI
import QotaFolioCore

public struct SettingsUpdatesSection: View {
    private let updater: any SettingsUpdating

    public init(updater: any SettingsUpdating) {
        self.updater = updater
    }

    public var body: some View {
        Form {
            switch updater.updateCheckAvailability {
            case .unavailable:
                Section { SettingsUpdatesUnavailableNotice() }
            case .notInThisBuild:
                Section { SettingsUpdatesDevelopmentNotice() }
            case .busy, .ready:
                controls
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var controls: some View {
        Section {
            Toggle(
                qfLocalized("settings.updates.automatic", defaultValue: "Update QotaFolio automatically", comment: "The one update switch: on, QotaFolio looks every hour and installs a new version with no question."),
                isOn: Binding(get: { updater.isAutomatic }, set: { updater.isAutomatic = $0 })
            )
            .accessibilityIdentifier("qotafolio.settings.updates.automatic")
        }

        Section {
            Button {
                updater.checkForUpdates()
            } label: {
                Label(
                    qfLocalized("settings.updates.checkNow", defaultValue: "Check for Updates…", comment: "Manually check for a QotaFolio update."),
                    systemImage: "arrow.triangle.2.circlepath"
                )
            }
            .disabled(updater.updateCheckAvailability != .ready)
            .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
            .accessibilityIdentifier("qotafolio.settings.updates.checkNow")
        }
    }
}

/// The one sentence shown when the updater is not running.
///
/// It *replaces* the update controls rather than sitting above them. A live toggle over an
/// updater that never started is a worse lie than an absent toggle: it invites the user to
/// configure something that cannot happen, and it keeps a Check button on screen whose only
/// effect is to reproduce the failure.
///
/// The sentence does not name the fault. Every failure that reaches here is a fault in the
/// bundle we shipped — a public key that is not 32 bytes of base64, a missing XPC service, a
/// bundle with no identifier or version — and none of them is anything the reader did or can
/// repair. What they can do is get a copy that works, so that is what the sentence says. The
/// fault itself goes to the unified log as a machine code.
struct SettingsUpdatesUnavailableNotice: View {
    var body: some View {
        Label(
            qfLocalized(
                "settings.updates.unavailable",
                defaultValue: "This copy of QotaFolio cannot update itself. Download the app again to get future versions.",
                comment: "Shown in place of the update controls when the updater could not start."
            ),
            systemImage: "exclamationmark.triangle"
        )
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("qotafolio.settings.updates.unavailable")
    }
}

/// The one sentence a development build shows in place of the update controls. It has no updater, so that it never
/// replaces itself with the release, and nothing is wrong.
struct SettingsUpdatesDevelopmentNotice: View {
    var body: some View {
        Label(
            qfLocalized(
                "settings.updates.development",
                defaultValue: "This is a development build of QotaFolio. It does not update itself, so that it never replaces itself with the release.",
                comment: "Shown in place of the update controls in a development build, which has no updater."
            ),
            systemImage: "hammer"
        )
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("qotafolio.settings.updates.development")
    }
}
