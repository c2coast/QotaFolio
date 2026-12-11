import Graph
import Health
import Kit
import QotaFolioCore
import SwiftUI

/// The panel's first steps: one plate under the cards, or under the empty state's own ask for an account, that lists
/// each first step with its button. A step that is done leaves, and the plate goes with the last one. The cross
/// closes the steps for good; Settings keeps the whole list under Health, and the cross's tip says so.
///
/// A step leaves on the card's spring, by its height and a dissolve together, and someone who asked for less
/// movement sees it go in one frame. Nothing else moves: the plate is still while the panel is open.
public struct FirstStepsView: View {
    private let board: HealthBoard
    /// Parts the panel already asks for elsewhere: the empty state asks for an account itself.
    private let elsewhere: Set<HealthLine.Part>

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(board: HealthBoard, elsewhere: Set<HealthLine.Part> = []) {
        (self.board, self.elsewhere) = (board, elsewhere)
    }

    public var body: some View {
        let steps = board.firstSteps.filter { !elsewhere.contains($0.part) }
        VStack(spacing: 0) {
            if !steps.isEmpty {
                plate(steps)
                    .transition(.opacity)
            }
        }
        .animation(PanelMotion.card(reduceMotion: reduceMotion), value: steps.map(\.id))
    }

    private func plate(_ steps: [HealthLine]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text(qfLocalized("firstSteps.title", defaultValue: "First steps", comment: "The heading of the panel's list of the steps that set QotaFolio up."))
                    .font(Tokens.Typography.title.font)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                PanelChromeButton(
                    symbol: "xmark",
                    label: qfLocalized("firstSteps.close", defaultValue: "Close the first steps", comment: "The spoken name of the cross that closes the panel's first steps for good."),
                    help: qfLocalized(
                        "firstSteps.close.help",
                        defaultValue: "Close the first steps. Settings keeps the whole list under Health.",
                        comment: "The tip on the cross that closes the panel's first steps: where the list stays."
                    )
                ) { board.closeFirstSteps() }
                .frame(width: PanelMetrics.hitTarget, height: PanelMetrics.hitTarget)
                .accessibilityIdentifier("qotafolio.firstSteps.close")
            }
            .padding(.trailing, -10)
            .frame(minHeight: PanelMetrics.headerHeight)

            ForEach(steps) { line in
                Divider().opacity(0.6)
                HealthRow(line: line, showsState: false, identifier: "qotafolio.firstSteps") {
                    Task { await board.press(line) }
                }
                .padding(.vertical, 10)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, PanelMetrics.cardPadding)
        .padding(.vertical, 6)
        .background { PanelPlate() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("qotafolio.firstSteps")
    }
}
