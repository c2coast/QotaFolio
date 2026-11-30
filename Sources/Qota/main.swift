import Foundation
import Kit
import QotaFolioModel

// `qota` — QotaFolio's terminal command.
//
// Reads the app's store, `history.sqlite`, opened to read only: the accounts and their readings. It
// prints the current usage of every account the person has not hidden. No daemon, no socket, no
// network, never a token. It ships inside the app at Contents/MacOS/qota and takes its identity from
// that app, so a development build's `qota` reads the development build's store and nobody else's.

nonisolated enum QotaExit: Int32 {
    case ok = 0
    case usage = 64
    case noApp = 2
    case unreadable = 3
}

nonisolated func usage() -> String {
    """
    usage: qota status [--json]
           qota --version
           qota --help

    Prints every account's current usage as QotaFolio last saw it, in the words of its card: each
    limit the provider reports, the percentage used, when it resets, and for the week and the
    model's week whether it lasts.
    --json prints the same as one document (schema \(StatusReport.schemaVersion)).
    """
}

/// The app bundle this command ships inside: three directories up from the executable.
nonisolated func hostIdentity() -> AppIdentity? {
    guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
    let appURL = executable
        .deletingLastPathComponent()   // MacOS
        .deletingLastPathComponent()   // Contents
        .deletingLastPathComponent()   // QotaFolio.app
    guard appURL.pathExtension == "app",
          let host = Bundle(url: appURL),
          let identifier = host.bundleIdentifier,
          !identifier.isEmpty
    else { return nil }
    return AppIdentity(bundle: host)
}

nonisolated func fail(_ message: String, _ code: QotaExit) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code.rawValue)
}

nonisolated func run(arguments: [String]) async -> Never {
    var wantsJSON = false
    var command = "status"
    for argument in arguments.dropFirst() {
        switch argument {
        case "--json": wantsJSON = true
        case "--help", "-h", "help":
            print(usage())
            exit(QotaExit.ok.rawValue)
        case "--version", "version":
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            print("qota \(version ?? "development")")
            exit(QotaExit.ok.rawValue)
        case "status": command = "status"
        default:
            fail("qota: unknown argument \(argument)\n" + usage(), .usage)
        }
    }
    guard command == "status" else { fail(usage(), .usage) }

    guard let identity = hostIdentity() else {
        fail(
            "qota: run it from inside the app it ships in — for example\n" +
            "  /Applications/QotaFolio.app/Contents/MacOS/qota status",
            .usage
        )
    }

    let store = identity.historyStore(home: .homeDirectory)
    let now = clock(besideStore: store).now()
    guard FileManager.default.fileExists(atPath: store.path) else {
        fail("qota: QotaFolio has not run yet, or has no accounts. Open QotaFolio and add one.", .noApp)
    }

    // The accounts are read by the app's own rule: a store that never held one has none yet, and one
    // whose migration from 1.0.0 failed or did not finish cannot say which there are.
    let listed: [AccountConfig]
    var readings: [[Reading]] = [], newest: [SentReading] = [], askings: [Asking] = []
    do {
        let recorder = try Recorder(readingOnly: store)
        switch StoredAccounts(try await recorder.accounts()) {
        case .missing:
            fail("qota: QotaFolio has not run yet, or has no accounts. Open QotaFolio and add one.", .noApp)
        case .unreadable(let why):
            fail("qota: QotaFolio's accounts at \(store.path) cannot be read: \(why)", .unreadable)
        case .loaded(let kept):
            listed = kept
        }
        readings = try await recorder.recentReadings().map { $0.map(\.reading) }
        newest = try await recorder.newestReadings()
        askings = try await recorder.newestAskings()
        try recorder.close()
    } catch {
        fail("qota: QotaFolio's store at \(store.path) cannot be read by this build: \(error)", .unreadable)
    }

    let snapshot = { (id: QotaFolioModel.AccountID, provider: AccountProvider) in
        newest.first { $0.account == Kit.AccountID(id) }.map { UsageSnapshot($0, provider: provider) }
    }
    // The panel leaves out the accounts the person hid in Settings, and so does this command. The app keeps
    // the list in its preferences domain, which this process reads by the domain's name. This process's main
    // bundle is the app, and Foundation ignores a suite named after the main bundle, so it reads the domain whole.
    // The list keeps its ids in lower case and the store in upper case: they meet as UUIDs.
    let domain = UserDefaults.standard.persistentDomain(forName: identity.preferencesDomain)
    let hidden = HiddenAccounts.ids(stored: domain?[HiddenAccounts.key] as? [String])
    let reading = SurfaceReading(accounts: listed, newest: snapshot, readAt: now).hiding(hidden)

    let words = TimeWords(timeZone: .current, twelveHour: Locale.current.clockIsTwelveHour, now: now)
    let accounts = StatusReport.said(reading, readings, askings, words: words)

    if wantsJSON {
        print(StatusReport.json(StatusReport.document(accounts, newest: readings, observedAt: reading.observedAt)))
    } else if reading.accounts.isEmpty {
        print("No accounts yet. Open QotaFolio to add one.")
    } else {
        print(StatusReport.text(accounts, observedAt: reading.observedAt, words: words))
    }
    exit(QotaExit.ok.rawValue)
}

await run(arguments: CommandLine.arguments)
