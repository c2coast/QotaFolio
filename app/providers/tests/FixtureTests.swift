import ClaudeProvider
import CodexProvider
import Foundation
import Kit
import QotaFolioCore
import Testing

/// Every provider's fixtures: each raw answer in `providers/<name>/fixtures/`, with the status it came
/// with, gives what is written by hand beside it. The test finds the pairs itself, so a new provider's
/// fixtures need no test of their own. A failure names the file and the field.
@Suite("Every provider's fixtures")
struct FixtureTests {
    /// Each provider's parser, by the name of its folder. A later piece generates the catalog of
    /// providers, and this reads it.
    static func parser(_ provider: String) -> ((Data, Kit.AccountID, Date) throws(ParseFailure) -> SentReading)? {
        switch provider {
        case "claude": Claude.parse(_:of:at:)
        case "codex": Codex.parse(_:of:at:)
        default: nil
        }
    }

    /// The repository's root, four folders above this file.
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    static let fixtures = Fixture.all(in: root)

    static let account = Kit.AccountID("account-a")
    /// Tue 1 Dec 2026 10:00 UTC: the moment every fixture's answer came.
    static let moment = Date(timeIntervalSince1970: 1_796_119_200)

    @Test("Each provider has fixtures, and each fixture's provider has a parser")
    func found() {
        #expect(Set(Self.fixtures.map(\.provider)).isSuperset(of: ["claude", "codex"]))
        for provider in Set(Self.fixtures.map(\.provider)) where Self.parser(provider) == nil {
            Issue.record("providers/\(provider)/fixtures: no parser for \(provider). Name it in FixtureTests.parser until the catalog of providers lists it.")
        }
    }

    @Test("Each raw answer gives what is written beside it", arguments: fixtures)
    func fixture(_ fixture: Fixture) throws {
        let at = fixture.path
        guard let raw = fixture.raw, let expected = fixture.expected else {
            Issue.record("\(at): \(fixture.raw == nil ? "no raw answer" : "no reading written") beside it.")
            return
        }
        let sent = try Data(contentsOf: raw.url)
        let wanted = try JSONDecoder().decode(Expected.self, from: Data(contentsOf: expected.url))
        let parse = try #require(Self.parser(fixture.provider))

        // The status decides before any parse, as the poll does: only a 200 hands its body to the parser.
        let status = wanted.status ?? 200
        if case .fail(let refusal) = ProviderUsageErrorPolicy.disposition(status: status, retryAfter: nil) {
            let word = Self.word(refusal)
            if word != wanted.refused { Issue.record("\(at): the status \(status): expected \(wanted.refused.map { "to be refused as \($0)" } ?? "a parse"), got refused as \(word).") }
            return
        }
        if let refused = wanted.refused {
            Issue.record("\(at): expected to be refused as \(refused), got the status \(status), which is parsed.")
            return
        }

        let reading: SentReading
        do {
            reading = try parse(sent, Self.account, Self.moment)
        } catch {
            if error.sent != sent { Issue.record("\(at): the failure does not carry the answer's bytes.") }
            if error.reason != wanted.fails {
                Issue.record("\(at): expected \(wanted.fails.map { "the failure \"\($0)\"" } ?? "a reading"), got the failure \"\(error.reason)\".")
            }
            return
        }
        if let fails = wanted.fails {
            Issue.record("\(at): expected the failure \"\(fails)\", got a reading of \(reading.limits.count) limits.")
            return
        }
        for difference in reading.differences(from: try wanted.reading(of: Self.account, at: Self.moment)) {
            Issue.record("\(at): \(difference.field): expected \(difference.expected), got \(difference.got).")
        }
    }

    static func word(_ refusal: UsageProviderError) -> String {
        switch refusal {
        case .unauthorized: "unauthorized"
        case .rateLimited: "rateLimited"
        case .temporarilyUnavailable: "unavailable"
        case .invalidPayload: "invalidPayload"
        case .configuration: "configuration"
        }
    }
}

/// One raw answer and what is written beside it, `<name>.raw.json` and `<name>.reading.json`.
struct Fixture: Sendable, CustomTestStringConvertible {
    let provider: String
    let raw: Located?
    let expected: Located?

    /// A file, and its path from the repository's root, by which a failure names it.
    struct Located: Sendable {
        let url: URL
        let path: String
    }

    var path: String { (raw ?? expected)!.path }
    var testDescription: String { path }

    /// Every pair of every provider's fixtures, and every half of a pair that is alone.
    static func all(in root: URL) -> [Fixture] {
        let files = FileManager.default
        let providers = (try? files.contentsOfDirectory(atPath: root.appending(path: "providers").path)) ?? []
        return providers.sorted().flatMap { provider -> [Fixture] in
            let folder = "providers/\(provider)/fixtures"
            let names = (try? files.contentsOfDirectory(atPath: root.appending(path: folder).path)) ?? []
            func located(_ name: String) -> Located? {
                names.contains(name) ? Located(url: root.appending(path: "\(folder)/\(name)"), path: "\(folder)/\(name)") : nil
            }
            let stems = Set(names.compactMap { name in
                [".raw.json", ".reading.json"].first(where: name.hasSuffix).map { String(name.dropLast($0.count)) }
            })
            return stems.sorted().map { Fixture(provider: provider, raw: located("\($0).raw.json"), expected: located("\($0).reading.json")) }
        }
    }
}
