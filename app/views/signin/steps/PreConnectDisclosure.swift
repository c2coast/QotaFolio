import SwiftUI

/// What QotaFolio does with a sign-in, said before he makes one.
struct PreConnectDisclosure: View {
    var body: some View {
        Label {
            Text("QotaFolio reads usage from your own account through the provider's sign-in, stores its token only in this Mac's Keychain, and is independent and not affiliated with Anthropic or OpenAI.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "lock.shield")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AXIdentifiers.authDisclosure)
    }
}
