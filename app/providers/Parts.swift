import ClaudeProvider
import CodexProvider
import Foundation
import Kit

/// Each provider's parts, by Kit's name for the provider: the folder that holds them, its usage request
/// and its parser. This is the one place the app names them. The Collector sends a provider's request
/// and reads its answer through it, and the fixture test and `tools/capture` find a parser through it.
/// The sign-in flows are named apart, in `ProviderSignIns`, because only the app's framework compiles
/// them. A catalog generated from `providers/*/` replaces both in a later piece.
nonisolated struct ProviderParts: Sendable {
    /// The provider's folder in `providers/`, such as `claude`.
    let folder: String
    let usage: UsageRequest
    let parse: @Sendable (Data, Kit.AccountID, Date) throws(ParseFailure) -> SentReading

    static func of(_ provider: Account.Provider) -> ProviderParts {
        switch provider {
        case .anthropic: ProviderParts(folder: "claude", usage: Claude.usage, parse: Claude.parse(_:of:at:))
        case .openai: ProviderParts(folder: "codex", usage: Codex.usage, parse: Codex.parse(_:of:at:))
        }
    }

    static let all = Account.Provider.allCases.map(of)
}
