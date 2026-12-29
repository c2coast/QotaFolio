import SwiftUI
import Kit
import Graph

/// What an opened card shows under its rows: the plan, and the account's own numbers, the extra
/// usage spent against its monthly cap or its prepaid credits, in Kit's sentence.
struct PlanLine: View {
    let now: AccountNow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let plan = now.plan {
                Text(plan)
                    .font(Tokens.Typography.label.font)
                Text("·").foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            // Kit says no money of an account that was never read. The opened card has always said this there.
            Text(now.spend ?? "No extra usage")
                .font(Tokens.Typography.bodyFigures.font)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }
}
