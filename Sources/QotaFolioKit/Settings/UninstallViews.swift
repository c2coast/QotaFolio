import Panes
import SwiftUI
import QotaFolioCore

/// Uninstall's three screens in Settings: the confirmation, which says what goes and what stays before anything goes;
/// the wait; and the end, which says what it could not remove and how a person removes that himself. The words are
/// `UninstallWords` and `UninstallStep.left`, in app/uninstall/. The state glyph is ink and never a hue, as on the
/// Health list: colour in QotaFolio says only how much of a limit is left.
public struct UninstallConfirmation: View {
    private let uninstall: any UninstallPresenting

    public init(uninstall: any UninstallPresenting) {
        self.uninstall = uninstall
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(UninstallWords.title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 6) {
                Text(UninstallWords.removesIntro)
                ForEach(UninstallWords.removes, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "minus.circle")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(line)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            // What cannot be taken back is read first, at full strength. What stays steps back.
            VStack(alignment: .leading, spacing: 8) {
                Text(UninstallWords.noWayBack)
                Text(UninstallWords.stays)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()

                // Escape cancels, and Return does nothing: an action that cannot be taken back is never the default.
                Button(qfLocalized("action.cancel", defaultValue: "Cancel", comment: "Cancel an in-progress operation.")) {
                    uninstall.cancelConfirmation()
                }
                .keyboardShortcut(.cancelAction)
                .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                .accessibilityIdentifier(AXIdentifiers.uninstallCancel)

                Button(UninstallWords.confirm, role: .destructive) {
                    uninstall.confirmRemoval()
                }
                .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                .accessibilityIdentifier(AXIdentifiers.uninstallConfirm)
            }
        }
        .padding(24)
        .frame(width: 460)
        .accessibilityIdentifier(AXIdentifiers.uninstallConfirmation)
    }
}

public struct UninstallRemoving: View {
    public init() {}

    public var body: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
            Text(UninstallWords.removing)
                .font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier(AXIdentifiers.uninstallProgress)
        .onAppear { AccessibilityAnnouncer.announce(UninstallWords.removing) }
    }
}

/// What happened, what is left and how to remove it by hand, then the one thing left to do: quit.
public struct UninstallFinished: View {
    private let problems: [UninstallStep]
    private let uninstall: any UninstallPresenting
    private let openLoginItems: () -> Void
    private let identifier: String
    private let access: AccessSettings
    @Environment(\.openURL) private var openURL

    public init(
        problems: [UninstallStep], uninstall: any UninstallPresenting, openLoginItems: @escaping () -> Void,
        identifier: String = AppIdentity.current.bundleID, access: AccessSettings = .current
    ) {
        (self.problems, self.uninstall, self.openLoginItems, self.identifier, self.access)
            = (problems, uninstall, openLoginItems, identifier, access)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(problems.isEmpty ? UninstallWords.done : UninstallWords.notDone(problems.count))
                        .font(.title3.weight(.semibold))
                    if problems.isEmpty || !problems.contains(.appMovedToTrash) {
                        Text(UninstallWords.doneDetail)
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: problems.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(problems.isEmpty ? .secondary : .primary)
                    .font(.title3)
            }

            if !problems.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(UninstallWords.leftIntro)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(problems, id: \.self) { problem in
                        row(problem.left(identifier: identifier, paneNames: access.paneNames))
                    }
                }
                .accessibilityIdentifier(AXIdentifiers.uninstallFailure)
            }

            Text(UninstallWords.kept)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button {
                    uninstall.quitAfterRemoval()
                } label: {
                    Text(qfLocalized("uninstall.quit", defaultValue: "Quit QotaFolio", comment: "Quit the app after it is uninstalled."))
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                .accessibilityIdentifier("qotafolio.uninstall.quit")
            }
        }
        .padding(24)
        .frame(maxWidth: 520, alignment: .leading)
        .accessibilityIdentifier(AXIdentifiers.uninstallSuccess)
    }

    /// One thing left: what it is, how to remove it, and the button that takes the first move.
    private func row(_ left: UninstallStep.Left) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(left.what)
                    .font(.body.weight(.medium))
                Spacer(minLength: 8)
                if let help = left.help {
                    button(help)
                }
            }
            Text(left.byHand)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func button(_ help: UninstallStep.Help) -> some View {
        switch help {
        case .showInFinder:
            Button("Show in Finder") { uninstall.showApplicationInFinder() }
                .accessibilityIdentifier(AXIdentifiers.uninstallShowInFinder)
        case .openAccessSettings:
            Button("Open System Settings…") { openURL(access.address) }
                .accessibilityIdentifier("qotafolio.uninstall.openAccessSettings")
        case .openLoginItems:
            Button("Open Login Items…") { openLoginItems() }
                .accessibilityIdentifier("qotafolio.uninstall.openLoginItems")
        }
    }
}
