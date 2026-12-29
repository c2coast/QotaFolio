import Kit
import Graph
import SwiftUI
import QotaFolioCore

/// The one sentence for an item macOS refused to host, drawn where the panel opens.
///
/// Control Center decides whether a third-party status item is on the bar, and its gate is
/// System Settings → Menu Bar → "Allow in the Menu Bar". A refused item is drawn into a window
/// nobody can see (`MenuBarPlacement`), so the panel — opened centred under the bar, as
/// `layoutPanel` does without an anchor — is the only place the person can be told.
public struct MenuBarPlacementAdvisoryRow: View {
    @Environment(\.openURL) private var openURL

    public init() {}

    public var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "menubar.rectangle")
                .font(Tokens.Typography.advisoryGlyph.font)
                .foregroundStyle(.secondary)
                .frame(width: PanelMetrics.markSize, height: PanelMetrics.markSize)
                .accessibilityHidden(true)
            Text("macOS has hidden QotaFolio's batteries. Turn them on in System Settings → Menu Bar.")
                .font(Tokens.Typography.body.font)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                openMenuBarSettings()
            } label: {
                Text("Open…")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(minHeight: PanelMetrics.hitTarget)
            .help("Open System Settings → Menu Bar")
        }
        .padding(PanelMetrics.cardPadding)
        .background { PanelPlate() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXIdentifiers.menuBarPlacementAdvisory)
    }

    private func openMenuBarSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") else { return }
        openURL(url)
    }
}
