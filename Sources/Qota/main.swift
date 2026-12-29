import Darwin
import Foundation
import Health
import Hub
import Kit
import QotaFolioModel

// `qota` — QotaFolio's terminal command.
//
// `status` and `usage` read the app's store, `history.sqlite`, opened to read only: the accounts and their
// readings. They print the current usage of every account the person has not hidden: `status` for a person,
// `usage` for an agent. Given a launch, `usage` reads the store's record of work too, and prints what share of each
// Claude account's week the launch is likely to take. `room` asks the running app's hub, over its socket, for the Room's
// text, and `socket` prints that socket's path. No daemon, no network, never a token. It ships inside the app at
// Contents/MacOS/qota and takes its identity from that app, so a development build's `qota` reads the
// development build's store and asks its hub, and nobody else's.

nonisolated enum QotaExit: Int32 {
    case ok = 0
    case usage = 64
    case noApp = 2
    case unreadable = 3
    /// The app is running and did not answer within the deadline.
    case silent = 4
    /// The app that is running does not know the question: it is older than this `qota`.
    case older = 5
}

nonisolated func usage() -> String {
    """
    usage: qota status [--json]
           qota usage [<count> <model> <effort> [<minutes>]]...
           qota room [agent]
           qota socket
           qota doctor
           qota --version
           qota --help

    status prints every account's current usage as QotaFolio last saw it, in the words of its card:
    each limit the provider reports, the percentage used, when it resets, and for the week and the
    model's week whether it lasts. --json prints the same as one document (schema \(StatusReport.schemaVersion)).
    usage prints the same rows for an agent to read cold: the moment with its date and zone, how old
    each account's reading is, and how to read a forecast. With QOTA_SESSION_WEEK set to the ISO time at which
    the session's week resets, it also says which account the session runs on, when exactly one matches.
    Given a launch of agents, usage prints instead what share of each Claude account's week the launch is likely to take,
    from this person's own record of work, and whether that fits in what is left. A launch is one group or more,
    each a count, a model (fable, opus, sonnet, haiku), an effort (low, medium, high, xhigh, max) and, when a
    length is known, its minutes: qota usage 6 opus high 60 4 sonnet medium.
    room prints every agent of the Claude Code session it runs in, from QotaFolio's Room: each one's model,
    effort, context and what it is doing. Outside a session it prints every session. room <agent> prints
    one agent that has not ended, named by its number, lead, or its name, with its latest lines.
    doctor prints what is set up and what has stopped working, one line for each part, with the step to take when
    there is one. The running app writes it, because macOS judges its permissions for each program. When the app
    is not running, doctor says so and exits 2.
    socket prints the path of the app's socket, which the plugin posts to and room asks through.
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

/// The app this command ships in, or the exit that says to run it from there.
nonisolated func hostIdentity(_ command: String) -> AppIdentity {
    guard let identity = hostBundle().flatMap(AppIdentity.init(bundle:)) else {
        fail(
            "qota: run it from inside the app it ships in — for example\n" +
            "  /Applications/QotaFolio.app/Contents/MacOS/qota \(command)",
            .usage
        )
    }
    return identity
}

/// The terminal's columns when the output is a terminal, so a row fits on one line. Nil for a pipe or a file.
nonisolated func terminalWidth() -> Int? {
    guard isatty(STDOUT_FILENO) == 1 else { return nil }
    var size = winsize()
    return ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0 && size.ws_col > 0 ? Int(size.ws_col) : nil
}

/// `qota room [agent]`: the hub's text, or one sentence that says why there is none.
nonisolated func room(_ identity: AppIdentity, agent: String?) -> Never {
    switch Hub.askRoom(identity.hubSocket(home: .homeDirectory), agent: agent, width: terminalWidth()) {
    case .answer(200, let text):
        FileHandle.standardOutput.write(Data(text.utf8))
        exit(QotaExit.ok.rawValue)
    case .answer(404, _), .answer(410, _):
        fail("The QotaFolio that is running is older than this qota. Quit it and open it again.", .older)
    case .answer(let status, let text):
        let said = text.split(separator: "\n").first.map(String.init) ?? "it answered \(status)."
        fail("qota: QotaFolio could not read the room: \(said)", .unreadable)
    case .notRunning:
        fail("QotaFolio is not running. Open it, and the room fills as agents report.", .noApp)
    case .silent:
        fail("QotaFolio did not answer within 3 seconds.", .silent)
    case .failed(let errno):
        fail("qota: QotaFolio could not be asked for the room: \(String(cString: strerror(errno)))", .unreadable)
    }
}

/// `qota doctor`: the Health list's text from the running app. The app is the one that knows its permissions, so
/// `qota` asks it. When it is not running, the first line says so and what to do, and the exit is 2.
nonisolated func doctor(_ identity: AppIdentity) -> Never {
    switch Hub.askHealth(identity.hubSocket(home: .homeDirectory)) {
    case .answer(200, let text):
        FileHandle.standardOutput.write(Data(text.utf8))
        exit(QotaExit.ok.rawValue)
    case .answer(404, _), .answer(410, _):
        fail("The QotaFolio that is running is older than this qota. Quit it and open it again.", .older)
    case .answer(let status, let text):
        let said = text.split(separator: "\n").first.map(String.init) ?? "it answered \(status)."
        fail("qota: QotaFolio could not write its health: \(said)", .unreadable)
    case .notRunning:
        let version = hostBundle()?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        FileHandle.standardOutput.write(Data(Health.textWhenNotRunning(version: version).utf8))
        exit(QotaExit.noApp.rawValue)
    case .silent:
        fail("QotaFolio did not answer within 3 seconds.", .silent)
    case .failed(let errno):
        fail("qota: QotaFolio could not be asked for its health: \(String(cString: strerror(errno)))", .unreadable)
    }
}

nonisolated func run(arguments: [String]) async -> Never {
    // room and socket ask the running app, not the store. Every word after room names the agent.
    switch arguments.dropFirst().first {
    case "socket" where arguments.count == 2:
        print(hostIdentity("socket").hubSocket(home: .homeDirectory).path)
        exit(QotaExit.ok.rawValue)
    case "doctor" where arguments.count == 2:
        doctor(hostIdentity("doctor"))
    case "room":
        let agent = arguments.dropFirst(2).joined(separator: " ")
        room(hostIdentity("room"), agent: agent.isEmpty ? nil : agent)
    default:
        break
    }

    var wantsJSON = false
    var command = "status"
    var launch: [String] = []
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
        // After `usage`, every word that is no option is the launch's, and `FanOut` says what is wrong with it.
        case _ where command == "usage": launch.append(argument)
        case "status", "usage": command = argument
        default:
            fail("qota: unknown argument \(argument)\n" + usage(), .usage)
        }
    }
    if command == "usage", wantsJSON { fail("qota: usage has no --json\n" + usage(), .usage) }
    // One line and no help after it: the plugin shows Claude the first line.
    let fanOut: FanOut?
    do {
        fanOut = try launch.isEmpty ? nil : FanOut(words: launch)
    } catch {
        fail("qota: \(error)", .usage)
    }

    let identity = hostIdentity(command)
    let store = identity.historyStore(home: .homeDirectory)
    let now = clock(besideStore: store).now()
    guard FileManager.default.fileExists(atPath: store.path) else {
        fail("qota: QotaFolio has not run yet, or has no accounts. Open QotaFolio and add one.", .noApp)
    }

    // The accounts are read by the app's own rule: a store that never held one has none yet, and one
    // whose migration from 1.0.0 failed or did not finish cannot say which there are.
    let kept: StoredUsage
    do {
        // The record of work answers a launch, and nothing else reads it.
        kept = try await StoredUsage(readingOnly: store, workSince: fanOut == nil ? nil : now.addingTimeInterval(-WorkRecord.window))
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
        // The week comes in the environment, not as an argument, so a `qota` that does not know it ignores it
        // where it would refuse an unknown argument. A value that is not a time is ignored.
        let week = SessionWeek(environment: ProcessInfo.processInfo.environment["QOTA_SESSION_WEEK"])
        if let fanOut, let record = kept.work {
            print(FitText.text(
                fanOut, kept.visible(hiding: hidden), hidden: kept.hidden(hidden), readings: kept.readings,
                askings: kept.askings, record: record, words: words, sessionWeek: week))
        } else {
            print(UsageText.text(kept.visible(hiding: hidden), readings: kept.readings, askings: kept.askings, words: words, sessionWeek: week, hidden: kept.hidden(hidden)))
        }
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
