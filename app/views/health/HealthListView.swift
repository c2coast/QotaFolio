import Health
import Kit
import QotaFolioCore
import SwiftUI

/// Settings' Health tab: every line of the Health list, each with its state and the step's button when it has one,
/// under the one sentence that counts what waits and what stopped. It reads the lines again once a second while its
/// window is the active one, and at once when it becomes active again, so a part that a person sets up in System
/// Settings is ok here when he comes back. A window that is not active reads once, when it shows or stops being active.
public struct HealthListView: View {
    private let board: HealthBoard
    @Environment(\.appearsActive) private var appearsActive

    public init(board: HealthBoard) {
        self.board = board
    }

    public var body: some View {
        Form {
            if let lines = board.lines {
                Section {
                    ForEach(lines) { line in
                        HealthRow(line: line, showsState: true, identifier: "qotafolio.health") {
                            Task { await board.press(line) }
                        }
                    }
                } header: {
                    Text(HealthLine.summary(of: lines))
                        .accessibilityIdentifier("qotafolio.health.summary")
                } footer: {
                    Text(qfLocalized(
                        "settings.health.terminal",
                        defaultValue: "qota doctor prints the same list in Terminal.",
                        comment: "One line under the Health list, naming the command that prints it."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .accessibilityIdentifier("qotafolio.health")
        .task(id: appearsActive) {
            guard appearsActive else { return await board.refresh() }
            await board.watch()
        }
    }
}
