import Foundation
import Kit
import OSLog
import Observation
import QotaFolioCore
import Synchronization
import Testing

/// Every recording, through the launch the app runs, at the recording's own moment: the stage seeds a
/// store in a temporary folder, the store opens with the migration from the recording's 1.0.0 files,
/// the catalog reads the accounts, the sweep runs on the recording's sign-ins in the item store in
/// memory, and the real Collector asks each account once through the player, as a launch does. Then
/// what each card says, its label and its value as `CardWords` makes them, equals `says.txt`, which
/// was worked by hand from the recording's numbers. So does the list's state, the recovery advisory,
/// and each spent limit that is back, in the alert's words.
///
/// Only the clock stands still: it is the recording's moment for every time the launch reads, and a
/// poll after the launch's never comes unless a test moves the clock and asks. A request the recording
/// answers with a hold is never answered; the card of its account is waiting.
@MainActor
struct CardsTests {
    /// Every folder of `recordings/usage/`.
    nonisolated static let recordings = ((try? FileManager.default.contentsOfDirectory(atPath: Recordings.folder("").path)) ?? []).filter { name in
        FileManager.default.fileExists(atPath: Recordings.folder(name).appending(path: "recording.json").path)
    }.sorted()

    @Test(.timeLimit(.minutes(1)), arguments: recordings)
    func `each card says what the recording's says.txt says, once the launch has asked`(name: String) async throws {
        let folder = Recordings.folder(name)
        let says = try Says.read(folder.appending(path: "says.txt"))
        let launched = try await Launched(folder)
        defer { launched.remove() }
        await launched.asked()
        let said = await launched.said()
        #expect(said.cards == says.cards, "\(name): the cards")
        #expect(said.list == says.list, "\(name): the list")
        #expect(said.advisory == says.advisory, "\(name): the advisory")
        #expect(said.back == says.back, "\(name): the spent limits that are back")
    }

    /// A setup issue is the one state no recording shows, because the launch's sweep marks an account
    /// whose sign-in is missing as needing a sign-in before the first asking. The app reaches it when a
    /// sign-in vanishes while it runs: the next asking finds none. Worked by hand from `face/says.txt`:
    /// Personal keeps the rows of its 14:05 reading. Five minutes later, past the three minutes the engine
    /// leaves between two requests, its asking says why it brought no reading and how old the numbers
    /// are, as `states`' Attilus does.
    @Test(.timeLimit(.minutes(1)))
    func `a sign-in that vanishes while the app runs leaves its card with a setup issue`() async throws {
        let launched = try await Launched(Recordings.folder("face"))
        defer { launched.remove() }
        await launched.asked()
        let personal = StageAccount.id(recording: "face", account: "Personal")
        try launched.itemStore.delete(CredentialReference(accountID: personal))
        launched.clock.advance(by: .seconds(300))
        let later = launched.recording.moment.addingTimeInterval(300)
        launched.polling.requestRefresh(personal)
        await launched.until { launched.polling.askings[personal]?.at == later }
        let said = await launched.said(at: later)
        #expect(said.cards.first == Says.Card(
            label: "Personal, Anthropic",
            value: "Weekly, 47% used, resets Fri 13:00, lasts with about 46% left. "
                + "Fable, 8% used, resets Fri 13:00, lasts with about 91% left. "
                + "Session, 38% used, resets Thu 16:45. "
                + "No reading at Thu 14:10. The account’s setup needs a repair in Settings. "
                + "Numbers as of Thu 14:05."))
    }
}

/// The app as a launch on the stage leaves it, without the screen.
@MainActor
final class Launched {
    let recording: Recording
    let store: URL
    let catalog: AccountCatalog
    let polling: AccountsStore
    /// The launch's clock, which stands at the recording's moment until a test moves it.
    let clock: StandingClock
    /// The recording's sign-ins, as the vault keeps them.
    let itemStore: InMemoryItemStore

    init(_ folder: URL) async throws {
        store = try Stores.new()
        let stage = try await Stage.open(recording: folder, store: store, macNow: .now, say: { _ in })
        recording = stage.recording
        let moment = recording.moment
        let clock = StandingClock(at: moment)
        self.clock = clock
        itemStore = stage.itemStore
        let log = Logger(subsystem: "net.c2coast.QotaFolio.tests", category: "stage")
        let network = ProviderEndpointGuard(underlying: stage.player, log: Unheard())

        let record = await UsageRecord.opened(store: store, legacy: recording.legacyFiles, now: { moment }, log: log)
        catalog = AccountCatalog(recorder: record?.recorder)
        let vault = QotaFolioTokenVault(itemStore: stage.itemStore, transport: network, now: { moment }, sink: catalog, log: nil, revokers: [:])
        await catalog.load()
        let reauthenticated = await LaunchSweep.run(catalog: catalog, vault: vault)
        polling = AccountsStore(
            clock: clock, engine: UsagePollingEngine(clock: clock, vault: vault, transport: network, appVersion: "1.4.0"),
            activityLease: Unleased(), pathMonitorFactory: { StillPath() },
            systemConditions: { PollingSystemConditions(isLowPowerModeEnabled: false, thermalPressure: .nominal) },
            displayVisibilityProbe: { DisplayVisibility(areScreensAsleep: false, isSessionLocked: false) },
            history: record?.history)
        for id in reauthenticated.keys {
            Reconnect.settle(id, signedIn: nil, catalog: catalog, store: polling)
        }
        polling.reconcile(accounts: catalog.accounts, reauthenticated: reauthenticated)
        polling.start()
    }

    /// Returns once every account the launch asks has its asking kept.
    func asked() async {
        let moment = recording.moment
        let asked = catalog.accounts.filter { account in
            guard case .connected = account.authorizationState,
                  let played = recording.accounts.first(where: { StageAccount.id(recording: recording.name, account: $0.name) == account.id })
            else { return false }
            return !played.answers.values.contains { $0.first == .hold }
        }.map(\.id)
        await until { asked.allSatisfy { self.polling.askings[$0]?.at == moment } }
    }

    /// What the panel says at `moment`, the recording's when unsaid: each visible card, the list's
    /// state, the advisory, and each limit an account's newest reading finds back. The polling stops.
    func said(at moment: Date? = nil) async -> Says {
        let words = TimeWords(timeZone: recording.zone, now: moment ?? recording.moment)
        let hidden = Set(recording.accounts.filter(\.hidden).map { StageAccount.id(recording: recording.name, account: $0.name) })
        let visible = catalog.accounts.filter { !hidden.contains($0.id) }
        let cards = visible.map { account in
            let face = AccountFace.make(account: account, snapshot: polling.snapshots[account.id], status: polling.pollStatus[account.id])
            let now = AccountNow(readings: polling.readings[account.id] ?? [], asked: polling.askings[account.id], words: words)
            let said = CardWords(account: account, face: face, now: now, words: words, namesHidden: false)
            return Says.Card(label: said.label, value: said.value)
        }
        let list: String = switch catalog.loadState {
        case .loaded: "loaded"
        case .missing: "missing"
        case .unreadable: "unreadable"
        case .loading: "loading"
        }
        let advisory = catalog.recoveryAdvisory.flatMap { CatalogAdvisoryPresentation.make(advisory: $0, loadState: catalog.loadState)?.message }
        let back = visible.flatMap { account in
            SpentLimitBack.newest(in: polling.readings[account.id] ?? []).map { $0.sentence(account: account.name, words: words) }
        }
        await stop()
        return Says(cards: cards, list: list, advisory: advisory, back: back)
    }

    /// Stops the polling and closes the store once every asking in flight is kept.
    func stop() async {
        await polling.beginStop().wait()
        await polling.history?.settled()
        await polling.closeHistory()
    }

    func remove() {
        Stores.remove(store)
    }

    /// Returns once `done` holds, waking at each change of what it reads, and not before.
    func until(_ done: @escaping @MainActor () -> Bool) async {
        while !done(), !Task.isCancelled {
            let wake = Wake()
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    wake.set(continuation)
                    let now = withObservationTracking { done() } onChange: { wake.fire() }
                    if now { wake.fire() }
                }
            } onCancel: {
                wake.fire()
            }
        }
    }
}

/// One continuation, resumed once, by whichever comes first.
private final class Wake: Sendable {
    private let state = Mutex<(continuation: CheckedContinuation<Void, Never>?, fired: Bool)>((nil, false))

    func set(_ continuation: CheckedContinuation<Void, Never>) {
        let fired = state.withLock { state in
            state.continuation = continuation
            return state.fired
        }
        if fired { fire() }
    }

    func fire() {
        let continuation = state.withLock { state in
            defer { (state.continuation, state.fired) = (nil, true) }
            return state.continuation
        }
        continuation?.resume()
    }
}

/// `says.txt`: what the panel says, worked by hand. `#` starts a comment. An unindented line is a
/// card's spoken label, and each indented line under it one sentence of its value, which the card
/// speaks joined by spaces. `list:` says the state of the list, `missing`, `loaded` or `unreadable`,
/// and is `loaded` when no line says it; `advisory:` is the recovery advisory, as the panel says it;
/// each `back:` is a spent limit that is back, in the alert's words.
struct Says: Equatable {
    struct Card: Equatable, CustomStringConvertible {
        let label: String
        var value: String

        var description: String { "\(label) | \(value)" }
    }

    var cards: [Card] = []
    var list = "loaded"
    var advisory: String?
    var back: [String] = []

    static func read(_ file: URL) throws -> Says {
        var says = Says()
        for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") {
            guard !line.hasPrefix("#"), !line.allSatisfy(\.isWhitespace) else { continue }
            let text = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix(" ") {
                guard let card = says.cards.indices.last else { throw Recording.Unreadable(description: "\(file.path): \(text) is under no card") }
                says.cards[card].value += (says.cards[card].value.isEmpty ? "" : " ") + text
            } else if text.hasPrefix("list: ") {
                says.list = String(text.dropFirst(6))
            } else if text.hasPrefix("advisory: ") {
                says.advisory = String(text.dropFirst(10))
            } else if text.hasPrefix("back: ") {
                says.back.append(String(text.dropFirst(6)))
            } else {
                says.cards.append(Card(label: text, value: ""))
            }
        }
        return says
    }
}
