import ClaudeProvider
import CodexProvider
import CryptoKit
import Foundation
import Kit

/// `tools/capture`: the providers' answers a store kept, written into a folder as they came, or read
/// again by today's parsers. It opens the store to read only, sends no request and needs no sign-in.
/// The shell script `tools/capture` builds this.
@main
enum CaptureTool {
    static let usage = """
        usage: tools/capture <history.sqlite> --into <folder> [--provider claude|codex]
               tools/capture <history.sqlite> --replay [--provider claude|codex]

        """

    /// A provider by the name of its folder, with its parser. A later piece generates the catalog of
    /// providers, and this reads it.
    struct Provider {
        let folder: String
        let parse: (Data, AccountID, Date) throws(ParseFailure) -> SentReading
    }

    static func provider(_ provider: Account.Provider) -> Provider {
        switch provider {
        case .anthropic: Provider(folder: "claude", parse: Claude.parse(_:of:at:))
        case .openai: Provider(folder: "codex", parse: Codex.parse(_:of:at:))
        }
    }

    static func main() async throws {
        var arguments = Array(CommandLine.arguments.dropFirst())
        var store: URL?, into: URL?, replay = false, only: String?
        while !arguments.isEmpty {
            let argument = arguments.removeFirst()
            switch argument {
            case "--into" where !arguments.isEmpty: into = URL(fileURLWithPath: arguments.removeFirst(), isDirectory: true)
            case "--replay": replay = true
            case "--provider" where !arguments.isEmpty: only = arguments.removeFirst()
            case _ where !argument.hasPrefix("--") && store == nil: store = URL(fileURLWithPath: argument)
            default: fail(usage)
            }
        }
        let folders = Account.Provider.allCases.map { provider($0).folder }
        guard let store, (into == nil) == replay, only.map(folders.contains) ?? true else { fail(usage) }

        let recorder = try Recorder(readingOnly: store)
        var accounts: [Account] = []
        if case .held(let held) = try await recorder.accounts() { accounts = held }
        let answered = try await recorder.answered().compactMap { asked -> Answered? in
            let place = accounts.firstIndex { $0.id == asked.asking.account }
            let known = place.map { provider(accounts[$0].provider) }
            guard only == nil || known?.folder == only else { return nil }
            return Answered(asking: asked.asking, answer: asked.answer, place: place.map { $0 + 1 }, provider: known)
        }
        try recorder.close()
        if let into { try write(answered, into: into) } else { reread(answered) }
    }

    /// One asking and the answer the store kept of it, with its account's place in the list, from 1, and
    /// its provider. Both are absent for an account the store no longer lists.
    struct Answered {
        let asking: Asking
        let answer: Data
        let place: Int?
        let provider: Provider?

        var who: String {
            let account = if let place, let provider { "account \(place) (\(provider.folder))" } else { "an account the store does not list" }
            return "\(Self.stamp(asking.at, "yyyy-MM-dd HH:mm:ss")) UTC, \(account)"
        }

        static func stamp(_ date: Date, _ format: String) -> String {
            let formatter = DateFormatter()
            (formatter.locale, formatter.timeZone, formatter.dateFormat) = (Locale(identifier: "en_US_POSIX"), TimeZone(identifier: "UTC"), format)
            return formatter.string(from: date)
        }
    }

    /// Each answer once, as `<provider>-<time>-<hash>.raw.json`: its provider's folder name, the time of
    /// the first asking it answered, and the start of its SHA-256. The name is the content's, so a
    /// second run writes the same files.
    static func write(_ answered: [Answered], into folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var written = Set<Data>()
        for asked in answered {
            guard written.insert(asked.answer).inserted else { continue }
            let hash = SHA256.hash(data: asked.answer).prefix(4).map { String(format: "%02x", $0) }.joined()
            let name = "\(asked.provider?.folder ?? "unlisted")-\(Answered.stamp(asked.asking.at, "yyyyMMdd-HHmmss"))-\(hash).raw.json"
            try asked.answer.write(to: folder.appending(path: name))
            print("  \(name)")
        }
        print("""
            Wrote \(written.count) answers into \(folder.path).
            They are real answers. Before one becomes a fixture in providers/<name>/fixtures/, rename it for the \
            state it shows and make up every number, amount, currency, time and name in it. The repository is public.
            """)
    }

    /// Today's parser over every answer, beside what the store kept of it: the same reading, a reading
    /// that differs, or a failure. It names what differs and never a value, because the values are a
    /// person's own.
    static func reread(_ answered: [Answered]) {
        var counts: [String: Int] = [:]
        for asked in answered {
            let (outcome, line) = reread(asked)
            counts[outcome, default: 0] += 1
            print("\(asked.who): \(line)")
        }
        let order = ["same", "differs", "fails", "not read"]
        print("\(answered.count) answers: " + order.map { "\(counts[$0, default: 0]) \($0)" }.joined(separator: ", ") + ".")
    }

    static func reread(_ asked: Answered) -> (outcome: String, line: String) {
        guard let provider = asked.provider else { return ("not read", "not read: its provider is not known") }
        switch asked.asking.outcome {
        case .reading(let kept):
            do {
                let differences = try provider.parse(asked.answer, kept.account, kept.at).differences(from: kept)
                if differences.isEmpty { return ("same", "same") }
                return ("differs", "differs in " + differences.map(\.field).joined(separator: ", "))
            } catch {
                return ("fails", "fails, where the store kept a reading: \(error.reason)")
            }
        case .noReading(.unreadableAnswer):
            do {
                let now = try provider.parse(asked.answer, asked.asking.account, asked.asking.at)
                return ("differs", "reads now, where the store kept no reading: \(now.limits.count) limits")
            } catch {
                return ("fails", "fails, as it did: \(error.reason)")
            }
        case .noReading(let why):
            return ("not read", "not read: the store kept no reading, \(why.rawValue), which no parse decided")
        }
    }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data(message.utf8))
        exit(2)
    }
}
