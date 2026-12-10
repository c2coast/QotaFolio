import Foundation
import Kit
import QotaFolioModel

// `qota` — QotaFolio's terminal command.
//
// Reads the app's store, `history.sqlite`, opened to read only: the accounts and their readings. It
// prints the current usage of every account the person has not hidden: `status` for a person, `usage`
// for an agent. No daemon, no socket, no network, never a token. It ships inside the app at
// Contents/MacOS/qota and takes its identity from that app, so a development build's `qota` reads the
// development build's store and nobody else's.

nonisolated enum QotaExit: Int32 {
    case ok = 0
    case usage = 64
    case noApp = 2
    case unreadable = 3
}

nonisolated func usage() -> String {
    """
    usage: qota status [--json]
           qota usage
           qota --version
           qota --help

    status prints every account's current usage as QotaFolio last saw it, in the words of its card:
    each limit the provider reports, the percentage used, when it resets, and for the week and the
    model's week whether it lasts. --json prints the same as one document (schema \(StatusReport.schemaVersion)).
    usage prints the same rows for an agent to read cold: the moment with its date and zone, how old
    each account's reading is, and how to read a forecast.
    """
}

/// The app bundle this command ships inside: three directories up from the executable, with every link on
/// the way resolved, so `~/.local/bin/qota` finds the app too. `Bundle.main` is the link's folder then.
nonisolated func hostBundle() -> Bundle? {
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
    return host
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
            let version = hostBundle()?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            print("qota \(version ?? "development")")
            exit(QotaExit.ok.rawValue)
        case "status", "usage": command = argument
        default:
            fail("qota: unknown argument \(argument)\n" + usage(), .usage)
        }
    }
    if command == "usage", wantsJSON { fail("qota: usage has no --json\n" + usage(), .usage) }

    guard let identity = hostBundle().map(AppIdentity.init(bundle:)) else {
        fail(
            "qota: run it from inside the app it ships in — for example\n" +
            "  /Applications/QotaFolio.app/Contents/MacOS/qota \(command)",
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
    let kept: StoredUsage
    do {
        kept = try await StoredUsage(readingOnly: store)
    } catch {
        fail("qota: QotaFolio's store at \(store.path) cannot be read by this build: \(error)", .unreadable)
    }
    let listed: [AccountConfig]
    switch kept.accounts {
    case .missing:
        fail("qota: QotaFolio has not run yet, or has no accounts. Open QotaFolio and add one.", .noApp)
    case .unreadable(let why):
        fail("qota: QotaFolio's accounts at \(store.path) cannot be read: \(why)", .unreadable)
    case .loaded(let accounts):
        listed = accounts
    }

    // The panel leaves out the accounts the person hid in Settings, and so does this command. The app keeps
    // the list in its preferences domain, which this process reads by the domain's name. This process's main
    // bundle is the app, and Foundation ignores a suite named after the main bundle, so it reads the domain whole.
    // The list keeps its ids in lower case and the store in upper case: they meet as UUIDs.
    let domain = UserDefaults.standard.persistentDomain(forName: identity.preferencesDomain)
    let hidden = HiddenAccounts.ids(stored: domain?[HiddenAccounts.key] as? [String])
    let words = TimeWords(timeZone: .current, twelveHour: Locale.current.clockIsTwelveHour, now: now)

    if command == "usage" {
        print(UsageText.text(kept.visible(hiding: hidden), readings: kept.readings, askings: kept.askings, words: words))
        exit(QotaExit.ok.rawValue)
    }

    let snapshot = { (id: QotaFolioModel.AccountID, provider: AccountProvider) in
        kept.newest.first { $0.account == Kit.AccountID(id) }.map { UsageSnapshot($0, provider: provider) }
    }
    let reading = SurfaceReading(accounts: listed, newest: snapshot, readAt: now).hiding(hidden)
    let readings = kept.readings.map { $0.map(\.reading) }
    let accounts = StatusReport.said(reading, readings, kept.askings, words: words)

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
