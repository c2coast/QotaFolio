import SwiftUI
import Kit
import Graph
import QotaFolioCore

public struct AboutView: View {
    public init() {}

    public var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "hourglass")
                .font(Tokens.Typography.aboutGlyph.font)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)

            Text("QotaFolio")
                .font(.title.weight(.semibold))

            Text(versionText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Group {
                Text(qfLocalized(
                    "about.nonAffiliation",
                    defaultValue: "Anthropic, Claude, OpenAI, and ChatGPT are trademarks of their respective owners. QotaFolio is an independent product and is not affiliated with, endorsed by, or sponsored by Anthropic or OpenAI.",
                    comment: "Required trademark and non-affiliation statement."
                ))
                Text(qfLocalized(
                    "settings.privacy.leaves",
                    defaultValue: "QotaFolio sends nothing anywhere except its requests to Anthropic and OpenAI about your sign-ins and usage, and to GitHub, where it looks for a new version of itself every hour. With automatic updates turned off, it looks only when you press Check for Updates… in Settings. No analytics and no telemetry.",
                    comment: "What leaves the Mac: the requests to the providers and the look for a new version."
                ))
            }
            .font(.body)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 440)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return qfLocalized(
            "about.version",
            defaultValue: "Version \(version) (\(build))",
            comment: "App version and build number."
        )
    }
}
