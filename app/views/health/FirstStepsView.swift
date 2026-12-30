import Graph
import Health
import Kit
import SwiftUI

/// The panel's first steps: one plate under the cards, or under the empty state's own ask for an account, that lists
/// each first step with its button. A step that is done leaves, and the plate goes with the last one. The cross
/// closes the steps for good; Settings keeps the whole list under Health, and the cross's tip says so.
///
/// With no step to show it is nothing, and takes no gap of a stack: `above` is the space between it and what stands over
/// it, and comes and goes with the plate.
///
/// A step leaves on the card's spring, by its height and a dissolve together, and someone who asked for less
/// movement sees it go in one frame. Nothing else moves: the plate is still while the panel is open.
public struct FirstStepsView: View {
    private let board: HealthBoard
    /// Parts the panel already asks for elsewhere: the empty state asks for an account itself.
    private let elsewhere: Set<HealthLine.Part>
    private let above: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(board: HealthBoard, elsewhere: Set<HealthLine.Part> = [], above: Double = 0) {
        (self.board, self.elsewhere, self.above) = (board, elsewhere, above)
    }

    public var body: some View {
        let steps = board.firstSteps.filter { !elsewhere.contains($0.part) }
        VStack(spacing: 0) {
            if !steps.isEmpty {
                plate(steps)
                    .padding(.top, above)
                    .transition(.opacity)
            }
        }
        .animation(PanelMotion.card(reduceMotion: reduceMotion), value: steps.map(\.id))
    }

    private func plate(_ steps: [HealthLine]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text("First steps")
                    .font(Tokens.Typography.title.font)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                PanelChromeButton(
                    symbol: "xmark",
                    label: "Close the first steps",
                    help: "Close the first steps. Settings keeps the whole list under Health."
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
