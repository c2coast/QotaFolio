import AppKit
import SwiftUI

/// The step on which the person types a code on the provider's page: the code, the page, how long the code lasts, and, once
/// it has expired, a new one.
struct DeviceCodeStep: View {
    let userCode: String
    let verificationURL: URL
    let expiresAt: Date
    let providerName: String
    let requestNewCode: () -> Void
    let cancel: () -> Void

    @Environment(\.surfaceIsOnScreen) private var surfaceIsOnScreen
    /// The expiry is the app's time, and the countdown's ticks are the Mac's.
    @Environment(\.appClock) private var clock
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if surfaceIsOnScreen {
                Countdown(Ticks.ofCode(from: clock.macTime(of: clock.now()), until: clock.macTime(of: expiresAt))) { date in
                    content(now: clock.time(ofMac: date))
                }
            } else {
                content(now: clock.now())
            }
        }
    }

    private func content(now: Date) -> some View {
        let expired = now >= expiresAt
        let remaining = max(0, Int(ceil(expiresAt.timeIntervalSince(now))))

        return VStack(alignment: .leading, spacing: 16) {
            StepHeading(words: SignInWords.signIn(to: providerName))

            if expired {
                Label("Code expired", systemImage: "clock.badge.exclamationmark")
                    .font(.headline)
                    .foregroundStyle(.orange)

                Text(verbatim: "\(SignInWords.newCode) to continue. The \(providerName) authorization page remains the correct page.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Open the page below and enter this code:")
                    .font(.body)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Text(userCode)
                        .font(.system(.title2, design: .monospaced, weight: .semibold))
                        .textSelection(.enabled)
                        .accessibilityLabel(Text(verbatim: "\(providerName) device code"))
                        .accessibilityValue(spokenDeviceCode(userCode))
                        .accessibilityIdentifier(AXIdentifiers.deviceCode)

                    Spacer()

                    Button {
                        copy(userCode, concealed: true)
                        AccessibilityAnnouncer.announce("Code copied")
                    } label: {
                        Label("Copy code", systemImage: "doc.on.doc")
                    }
                    .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                    .accessibilityIdentifier(AXIdentifiers.deviceCodeCopy)
                }
                .padding(12)
                .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(verificationURL.absoluteString)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        openPageButton.fixedSize()
                        copyAddressButton.fixedSize()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        openPageButton
                        copyAddressButton
                    }
                }
            }

            Text(expired ? "" : expirationText(remaining))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .accessibilityIdentifier(AXIdentifiers.deviceCodeStatus)
                .accessibilityHidden(expired)

            HStack {
                CancelButton(cancel: cancel)

                Spacer()

                if expired {
                    Button(action: requestNewCode) {
                        Label(SignInWords.newCode, systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                    .accessibilityIdentifier(AXIdentifiers.deviceCodeGetNew)
                }
            }
        }
    }

    private var openPageButton: some View {
        Button {
            openURL(verificationURL)
        } label: {
            Label(String("Open \(providerName) authorization page"), systemImage: "arrow.up.forward.app")
        }
        .buttonStyle(.borderedProminent)
        .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
        .accessibilityIdentifier(AXIdentifiers.deviceCodeOpenPage)
    }

    private var copyAddressButton: some View {
        Button {
            copy(verificationURL.absoluteString)
            AccessibilityAnnouncer.announce("Web address copied")
        } label: {
            Label("Copy web address", systemImage: "link")
        }
        .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
        .accessibilityIdentifier(AXIdentifiers.deviceCodeCopyAddress)
    }

    private func expirationText(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let remainder = seconds % 60
        return "Code expires in \(minutes.formatted())m \(remainder.formatted())s"
    }

    /// Copies a value, marked as one that must not travel when it is `concealed`, which the code is.
    ///
    /// Clipboard managers read the clipboard and keep it, and Universal Clipboard sends it to the person's other devices.
    /// `org.nspasteboard.ConcealedType` is the mark that clipboard managers agreed on. It goes on before the string, so
    /// that the first reader of the string finds it. The page's address is public, and goes without it.
    private func copy(_ value: String, concealed: Bool = false) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if concealed {
            pasteboard.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        }
        pasteboard.setString(value, forType: .string)
    }
}
