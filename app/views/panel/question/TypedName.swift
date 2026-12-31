import Foundation

/// What stands in the field of the panel's rename question, and what the question makes of it. `RenamePrompt` draws it. The
/// account's own name can be saved too, and `AccountPresses.rename` says what comes of that.
nonisolated struct TypedName: Hashable, Sendable {
    let typed: String

    init(_ typed: String) { self.typed = typed }

    /// The name that Save hands on, without the spaces and line breaks round it.
    var trimmed: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    var canBeSaved: Bool { !trimmed.isEmpty }

    /// What the field lacks. `AccountPromptCaption` shows it, unless it has a refusal to show.
    var lacks: String? { canBeSaved ? nil : "Enter an account name." }
}
