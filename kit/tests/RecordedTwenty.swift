import Kit

/// The recording `twenty`: accounts of other recordings under names of its own, in its panel's order. Their
/// numbers are the ones `own` holds, as `twenty/recording.json` holds those recordings' own.
extension RecordedCard {
    static let all = own.merging(["twenty": twenty]) { $1 }

    private static let twenty = [
        card("face", "Personal", named: "Personal"),
        card("face", "Work", named: "Work"),
        card("face", "Venture", named: "Field notes and long-form writing for the spring catalogue"),
        card("face", "Spare", named: "Weekend"),
        card("mixed", "Research Claude", named: "Research"),
        card("mixed", "Archive Claude", named: "Archive"),
        card("failing", "Venture", named: "Client site"),
        card("spent-back", "Spare", named: "Spare"),
        card("mixed", "Family ChatGPT", named: "Family"),
        card("spent-signed-out", "Personal", named: "Night shift"),
        card("other-length", "Client", named: "Agency"),
        card("mixed", "Work ChatGPT", named: "Support desk"),
        card("mixed", "Personal Claude", named: "Experiments"),
        card("states", "Work", named: "Sandbox"),
        card("states", "Venture", named: "Translations"),
        card("new-account", "New account", named: "Newsletter"),
        card("failing", "Work", named: "Backup"),
        card("spent-signed-out", "Spare", named: "Old laptop"),
        card("states", "Spare", named: "Workshop"),
        card("credits-only", "Studio", named: "Studio"),
    ]

    /// The account `name` of `recording`, under its name in `twenty`.
    private static func card(_ recording: String, _ name: String, named new: String) -> RecordedCard {
        var card = own[recording]!.first { $0.account.name == name }!
        card.account = .made(new, card.account.provider, card.account.status)
        return card
    }
}
