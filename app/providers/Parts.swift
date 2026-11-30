import Foundation
import Kit

/// A provider's parts: the folder that holds them, its usage request and its parser. `tools/gen` writes each
/// provider's, `ProviderParts.all`, into `Catalog.swift` from the folders of `providers/`. The Collector sends
/// a provider's request and reads its answer through them, and the fixture test and `tools/capture` find a
/// parser through them.
nonisolated struct ProviderParts: Sendable {
    let provider: Provider
    /// The provider's folder in `providers/`, such as `claude`.
    let folder: String
    let usage: UsageRequest
    let parse: @Sendable (Data, Kit.AccountID, Date) throws(ParseFailure) -> SentReading

    /// The provider's parts. `tools/gen` writes `ProviderParts.all` and `Provider.all` from the same folders,
    /// so every provider has its parts.
    static func of(_ provider: Provider) -> ProviderParts {
        guard let parts = all.first(where: { $0.provider == provider }) else {
            preconditionFailure("\(provider.rawValue) has no parts: run tools/gen, which writes the providers and their parts from the same folders.")
        }
        return parts
    }
}
