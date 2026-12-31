import SwiftUI

/// The items of an account's menu, in their groups with a line between them, as `AccountItems` lists them. A card's `…`, a
/// right-click anywhere on the card, Control-Return on the card that has the keyboard and a row's `…` in Settings draw it.
struct AccountMenuItems: View {
    let groups: [[AccountItem]]
    /// The accessibility identifier of an item, or nil for one that has none.
    var identifier: (AccountItem.Action) -> String? = { _ in nil }
    let press: @MainActor (AccountItem.Action) -> Void

    var body: some View {
        ForEach(Array(groups.enumerated()), id: \.offset) { place, group in
            if place > 0 { Divider() }
            ForEach(group) { item in
                Button(role: item.isDestructive ? .destructive : nil) {
                    press(item.action)
                } label: {
                    if let symbol = item.symbol { Label(item.title, systemImage: symbol) } else { Text(item.title) }
                }
                .disabled(!item.mayBePressed)
                .accessibilityIdentifier(identifier(item.action) ?? "", isEnabled: identifier(item.action) != nil)
            }
        }
    }
}
