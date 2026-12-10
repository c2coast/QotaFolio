import Foundation
import Kit
import Store

/// `tools/migrate`: the app's one migration from version 1.0.0, run on any list of folders of its
/// files into any store, and the counts of a store. The shell script `tools/migrate` builds this.
@main
enum MigrateTool {
    static let usage = """
        usage: tools/migrate --from <folder> [--from <folder> …] --into <history.sqlite>
               tools/migrate <history.sqlite>

        """

    static func main() async throws {
        var arguments = Array(CommandLine.arguments.dropFirst())
        var from: [URL] = [], into: URL?, store: URL?
        while !arguments.isEmpty {
            let argument = arguments.removeFirst()
            switch argument {
            case "--from" where !arguments.isEmpty: from.append(URL(fileURLWithPath: arguments.removeFirst(), isDirectory: true))
            case "--into" where !arguments.isEmpty: into = URL(fileURLWithPath: arguments.removeFirst())
            case _ where !argument.hasPrefix("--") && store == nil: store = URL(fileURLWithPath: argument)
            default: fail(usage)
            }
        }
        if let into, !from.isEmpty, store == nil {
            let recorder = try Recorder(file: into)
            let carried: Recorder.Carried
            do {
                carried = try await recorder.migrate(from: from, at: Date())
            } catch {
                fail("The migration failed, and the store is as it was: \(error)\n")
            }
            print("Migrated from \(from.map(\.path).joined(separator: ", ")) into \(into.path):")
            if carried.accounts.isEmpty { print("  no accounts: the store held accounts already, or no folder holds a catalog") }
            for account in carried.accounts { print("  account " + describe(account)) }
            for readings in carried.readings {
                print("  \(readings.account.rawValue): \(readings.added) readings added, \(readings.present) held already")
            }
            for book in carried.unread { print("  not read, and left out: \(book)") }
            print("")
            try await printCensus(of: recorder, at: into)
            try recorder.close()
        } else if let store, from.isEmpty, into == nil {
            let recorder = try Recorder(readingOnly: store)
            try await printCensus(of: recorder, at: store)
            try recorder.close()
        } else {
            fail(usage)
        }
    }

    static func describe(_ account: Account) -> String {
        let status = switch account.status {
        case .connected: "connected"
        case .needsSignIn(let revision): "needs a sign-in" + (revision.map { ", failed revision \($0)" } ?? "")
        }
        return "\(account.id.rawValue) \(account.provider.rawValue) \"\(account.name)\" at place \(account.order), \(status)"
            + (account.identity == nil ? ", no provider identity" : ", with its provider identity")
    }

    static func printCensus(of recorder: Recorder, at file: URL) async throws {
        let census = try await recorder.census()
        print("The store \(file.path):")
        switch census.accounts {
        case .neverHeld: print("  never held an account")
        case .migrationUnsettled(let why): print("  never held an account, and its newest migration did not settle: \(why)")
        case .held(let accounts):
            print("  holds \(accounts.count) accounts")
            for account in accounts { print("    " + describe(account)) }
        }
        for count in census.readings {
            let limit = count.limit.map { kind -> String in
                let period = switch kind.period {
                case .week: "week"
                case .session: "session"
                case .other(let seconds): "\(seconds) s"
                }
                return "      carrying \(kind.name.map { "\($0)'s " } ?? "the ")\(period)"
            }
            print(limit.map { "\($0): \(count.count)" } ?? "  \(count.account.rawValue), \(count.source.rawValue): \(count.count) readings")
        }
        print("  \(census.answers) answers, \(census.askings) askings, \(census.watchSpans) watch spans")
        for run in census.migrations {
            let outcome = switch run.outcome {
            case .carried: "carried \(run.accounts ?? 0) accounts, added \(run.readingsAdded ?? 0) readings, held \(run.readingsPresent ?? 0) already"
                + (run.unread.isEmpty ? "" : ", and left out \(run.unread.count) books that did not read")
            case .failed(let why): "failed: \(why)"
            case .unfinished: "did not finish"
            }
            print("  migration at \(run.at.formatted(.iso8601)) from \(run.folders.count) folders: \(outcome)")
        }
    }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data(message.utf8))
        exit(2)
    }
}
