import SwiftUI
import Kit
import Graph

/// What an opened card shows under its rows: the plan, when the provider named one, and the account's
/// own numbers, the extra usage spent against its monthly cap or its prepaid credits, in Kit's sentence.
struct PlanLine: View {
    let plan: String?
    let spend: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let plan {
                Text(plan)
                    .font(Tokens.Typography.label.font)
                Text("·").foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            Text(spend)
                .font(Tokens.Typography.bodyFigures.font)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }
}
