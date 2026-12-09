import Foundation
import Kit
import QotaFolioCore
import Testing

/// `qota usage` on the recordings: each runs through the launch the app runs, as `CardsTests` runs it,
/// and then its store is read as the command reads it, through `StoredUsage`, and said by
/// `UsageText` at the recording's moment, in its zone. The text equals the section of `usage.txt`
/// beside this file, which was worked by hand from each recording's numbers and its `says.txt`.
@MainActor
struct UsageTests {
    nonisolated static let expected = (try? UsageExpected.read()) ?? []

    @Test(.timeLimit(.minutes(1)), arguments: expected)
    func `qota usage says what usage.txt says, once the launch has asked`(_ expected: UsageExpected) async throws {
        let launched = try await Launched(Recordings.folder(expected.recording))
        defer { launched.remove() }
        await launched.asked()
        await launched.stop()
        let kept = try await StoredUsage(readingOnly: launched.store)
        let said: String
        switch kept.accounts {
        case .missing: said = "exit: missing"
        case .unreadable: said = "exit: unreadable"
        case .loaded(let accounts):
            let recording = launched.recording
            let hidden = expected.everyAccountHidden ? Set(accounts.map(\.id))
                : Set(recording.accounts.filter(\.hidden).map { StageAccount.id(recording: recording.name, account: $0.name) })
            said = UsageText.text(kept.visible(hiding: hidden), readings: kept.readings, askings: kept.askings,
                                  words: TimeWords(timeZone: recording.zone, now: recording.moment))
        }
        #expect(said == expected.text)
    }

    /// The arguments above read the file without a word when it does not read; this says why.
    @Test func `usage.txt reads`() throws {
        #expect(try !UsageExpected.read().isEmpty)
    }
}

/// One section of `usage.txt`: the recording, whether every account of it is hidden, and the text.
struct UsageExpected: Sendable, CustomTestStringConvertible {
    let recording: String
    let everyAccountHidden: Bool
    let text: String

    var testDescription: String { recording + (everyAccountHidden ? ", every account hidden" : "") }

    static func read() throws -> [UsageExpected] {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "usage.txt")
        var sections: [(String, [String])] = []
        for line in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n") where !line.hasPrefix("#") {
            if line.hasPrefix("== ") {
                sections.append((String(line.dropFirst(3)), []))
            } else if !sections.isEmpty {
                sections[sections.count - 1].1.append(line)
            }
        }
        return sections.map { name, lines in
            let hidden = name.hasSuffix(", every account hidden")
            let text = lines.drop { $0.isEmpty }.reversed().drop { $0.isEmpty }.reversed().joined(separator: "\n")
            return UsageExpected(recording: hidden ? String(name.dropLast(", every account hidden".count)) : name,
                                 everyAccountHidden: hidden, text: text)
        }
    }
}
