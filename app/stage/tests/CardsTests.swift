import Foundation
import Kit
import OSLog
import Observation
import QotaFolioCore
@testable import QotaFolioKit
import Synchronization
import Testing

/// Every recording, through the launch the app runs, at the recording's own moment: the stage seeds a
/// store in a temporary folder, the store opens with the migration from the recording's 1.0.0 files,
/// the catalog reads the accounts, the sweep runs on the recording's sign-ins in the item store in
/// memory, and the real Collector asks each account once through the player, as a launch does. Then
/// what each card says, its label, its value and its header's note, as Kit's `AccountNow` says them of
/// what the app holds, equals `says.txt`, which was worked by hand from the recording's numbers. So does
/// what the menu bar's batteries say of the account, as `Strip` makes it, the list's state, the
/// recovery advisory, and each spent limit that is back, in the alert's words.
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
        #expect(said.cards.map(\.label) == says.cards.map(\.label), "\(name): the cards")
        for (card, pinned) in zip(said.cards, says.cards) {
            for line in Says.Line.allCases {
                #expect(card.lines[line] == pinned.lines[line], "\(name) | \(pinned.label) | \(line)")
            }
        }
        #expect(said.batteries == says.batteries, "\(name): the batteries with no account to draw")
        #expect(said.rest == says.rest, "\(name): what the batteries say of the accounts with none")
        #expect(said.list == says.list, "\(name): the list")
        #expect(said.advisory == says.advisory, "\(name): the advisory")
        #expect(said.back == says.back, "\(name): the spent limits that are back")
    }

    /// A setup issue is the one state no recording shows, because the launch's sweep marks an account
    /// whose sign-in is missing as needing a sign-in before the first asking. The app reaches it when a
    /// sign-in vanishes while it runs: the next asking finds none. Worked by hand from `face/says.txt`:
    /// Personal keeps the rows of its 14:05 reading. Five minutes later, past the three minutes the Collector
    /// leaves between two requests, its asking says why it brought no reading and how old the numbers
    /// are, as `states`' Attilus does, and the batteries keep the 53 and 62 left with both.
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
            lines: [
                .value: "Weekly, 47% used, resets Fri 13:00, lasts with about 46% left. "
                    + "Fable, 8% used, resets Fri 13:00, lasts with about 91% left. "
                    + "Session, 38% used, resets Thu 16:45. "
                    + "No reading at Thu 14:10. The account’s setup needs a repair in Settings. "
                    + "Numbers as of Thu 14:05.",
                .note: "As of Thu 14:05",
                .hover: "53% left this week, 62% this session, as of Thu 14:05. "
                    + "No reading at Thu 14:10. The account’s setup needs a repair in Settings",
                .aloud: "53 percent left this week, 62 percent this session, as of Thu 14:05. "
                    + "No reading at Thu 14:10. The account’s setup needs a repair in Settings",
            ]))
    }

    /// Worked by hand from `face/says.txt`: Spare's session is back at 14:52. Nothing was read since 14:05, so a
    /// minute later its header says nothing, its row says the reset, and the week says what it said at 14:05.
    @Test(.timeLimit(.minutes(1)))
    func `a used-up card stops saying when it is back once that time has passed`() async throws {
        let launched = try await Launched(Recordings.folder("face"))
        defer { launched.remove() }
        await launched.asked()
        let spare = await launched.said(at: launched.recording.moment.addingTimeInterval(48 * 60)).cards.last
        #expect(spare == Says.Card(
            label: "Spare, ChatGPT",
            lines: [
                .value: "Pro 20x. Weekly, 88% used, resets Fri 06:00, lasts with about 3% left. Session, reset Thu 14:52, not read since.",
                .hover: "12% left this week",
                .aloud: "12 percent left this week",
            ]))
    }

    /// The money is on the opened card alone, which `says.txt` does not write. Worked by hand in the head of
    /// `credits-only/says.txt`: 312 whole credits at four cents each.
    @Test(.timeLimit(.minutes(1)))
    func `the opened card of an account that runs on credits alone says its credits`() async throws {
        let launched = try await Launched(Recordings.folder("credits-only"))
        defer { launched.remove() }
        await launched.asked()
        let words = TimeWords(timeZone: launched.recording.zone, now: launched.recording.moment)
        #expect(launched.catalog.accounts.map { launched.now($0, words: words).spend } == ["312 credits ($12.48)"])
        await launched.stop()
    }

    /// Two states with no account to draw that no recording shows, because no launch ends in them: the app
    /// refuses to hide the last account, and shows nothing before its list is read.
    @Test(.timeLimit(.minutes(1)))
    func `with every account hidden, or the list still loading, the batteries say so`() async throws {
        let launched = try await Launched(Recordings.folder("hidden"))
        defer { launched.remove() }
        await launched.asked()
        let words = TimeWords(timeZone: launched.recording.zone, now: launched.recording.moment)
        #expect(launched.strip(of: [], words: words) == Strip(saying: "No accounts are visible. Open Settings to show one."))
        #expect(launched.strip(of: [], list: .loading, words: words) == Strip(saying: "Loading remaining quota."))
        await launched.stop()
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
            clock: clock, vault: vault, transport: network, appVersion: "1.4.0", subsystem: "net.c2coast.QotaFolio.tests",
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

    /// The account as the panel and the batteries say it, from what the app holds.
    func now(_ account: AccountConfig, words: TimeWords) -> AccountNow {
        AccountNow(Kit.Account(account), readings: polling.readings[account.id] ?? [], asked: polling.askings[account.id], words: words)
    }

    /// The menu bar's strip of the `visible` accounts, drawn to the week, as its item makes it.
    func strip(of visible: [AccountConfig], list: CatalogLoadState? = nil, words: TimeWords) -> Strip {
        let list: Strip.List = switch list ?? catalog.loadState {
        case .loading: .loading
        case .unreadable: .unreadable
        case .missing, .loaded: catalog.accounts.isEmpty ? .empty : .filled
        }
        return Strip(list, visible: visible, session: false) { now($0, words: words) }
    }

    /// What the panel and the batteries say at `moment`, the recording's when unsaid: each visible card
    /// with its battery's words, the list's state, the advisory, and each limit an account's newest reading
    /// finds back. The polling stops.
    func said(at moment: Date? = nil) async -> Says {
        let words = TimeWords(timeZone: recording.zone, now: moment ?? recording.moment)
        let hidden = Set(recording.accounts.filter(\.hidden).map { StageAccount.id(recording: recording.name, account: $0.name) })
        let visible = catalog.accounts.filter { !hidden.contains($0.id) }
        // The hover is a line for each account with a battery, in their order, and one for the rest. The voice is
        // one text, so each account's part is read from a strip of its own, and the rest's is what follows the
        // sentences of the accounts with a battery.
        let strip = strip(of: visible, words: words)
        let drawn = Array(visible.prefix(strip.batteries.count))
        let hovers = visible.isEmpty ? [] : strip.tooltip.components(separatedBy: "\n")
        #expect(hovers.count == drawn.count + (drawn.count < visible.count ? 1 : 0), "the hover has a line for each battery, and one for the rest")
        let rest = strip.spoken.dropping(self.strip(of: drawn, words: words).spoken).trimmingCharacters(in: .whitespaces)
        if visible.isEmpty { #expect(strip.spoken == "QotaFolio. \(strip.tooltip)", "the voice says what the hover says") }
        let cards = visible.enumerated().map { place, account in
            let now = self.now(account, words: words)
            guard place < drawn.count else {
                return Says.Card(label: now.label, lines: [.value: now.spoken, .note: now.note?.words].compactMapValues(\.self))
            }
            let aloud = self.strip(of: [account], words: words).spoken.dropping("QotaFolio. ")
            let part = aloud.dropping("\(account.name): ")
            return Says.Card(label: now.label, lines: [
                .value: now.spoken, .note: now.note?.words, .hover: hovers[place].dropping("\(account.name) "),
                .aloud: part == aloud ? aloud : String(part.dropLast()),
            ].compactMapValues(\.self))
        }
        let list: String = switch catalog.loadState {
        case .loaded: "loaded"
        case .missing: "missing"
        case .unreadable: "unreadable"
        case .loading: "loading"
        }
        let advisory = catalog.recoveryAdvisory.flatMap { CatalogAdvisoryPresentation.make(advisory: $0, loadState: catalog.loadState)?.message }
        let back = visible.flatMap { account in
            SpentLimitBack.newest(in: (polling.readings[account.id] ?? []).map(\.reading)).map { $0.sentence(account: account.name, words: words) }
        }
        await stop()
        return Says(cards: cards, list: list, advisory: advisory, back: back, batteries: visible.isEmpty ? strip.tooltip : nil,
                    rest: drawn.count < visible.count ? [.hover: hovers.last ?? "", .aloud: String(rest.dropLast())] : [:])
    }

    func stop() async {
        polling.stop()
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
