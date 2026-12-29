import Foundation
import Health
import Kit
@testable import QotaFolioKit
import Testing

/// What a person sees of the Health list and what its buttons do, on the board the panel and Settings read, with
/// facts written by hand and actions that record each press.
@MainActor
struct HealthBoardTests {
    /// The presses the board's actions were given, in order.
    final class Presses {
        var all: [String] = []
    }

    /// The Mac the board reads: its facts, which a test changes between reads.
    final class Mac {
        var facts: HealthFacts
        init(_ facts: HealthFacts) { self.facts = facts }
    }

    /// A preferences file of the test's own, in the temporary folder, which it removes at its end.
    struct Domain {
        let folder = FileManager.default.temporaryDirectory.appending(path: "health-board-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        var defaults: UserDefaults { UserDefaults(suiteName: folder.appending(path: "preferences").path)! }
        func remove() { try? FileManager.default.removeItem(at: folder) }
    }

    static func actions(_ presses: Presses) -> HealthActions {
        HealthActions(
            addAccount: { presses.all.append("addAccount") },
            signIn: { presses.all.append("signIn \($0.rawValue)") },
            connectClaudeCode: { presses.all.append("not attached") },
            turnDeckOn: { presses.all.append("turnDeckOn") },
            allowPanes: { presses.all.append("allowPanes") },
            updateAutomatically: { presses.all.append("updateAutomatically") },
            openAtLogin: { presses.all.append("openAtLogin") },
            openLoginItemsSettings: { presses.all.append("openLoginItemsSettings") }
        )
    }

    /// A first launch: no account, Claude Code not connected, no permission, and the login item off.
    static let firstLaunch = HealthFacts(
        accounts: [], connection: .notConnected, deckIsOn: true, panesAreAllowed: false, paneNames: ["Accessibility"],
        login: .off, sessions: SessionsFact(count: 0, onUnknownAccount: 0, withoutWeek: 0)
    )

    /// A board that reads whatever `facts` holds at each read, with the connect action attached.
    static func board(_ defaults: UserDefaults, _ presses: Presses, _ mac: Mac) -> HealthBoard {
        let board = HealthBoard(defaults: defaults, actions: actions(presses))
        board.attach(read: { Health.lines(mac.facts) }, connectClaudeCode: { presses.all.append("connectClaudeCode") })
        return board
    }

    @Test("Before the first read there is no step; after it, the first launch's four steps, and a step that is done leaves")
    func stepsLeave() async {
        let domain = Domain()
        defer { domain.remove() }
        let mac = Mac(Self.firstLaunch)
        let board = Self.board(domain.defaults, Presses(), mac)
        #expect(board.firstSteps.isEmpty)
        await board.refresh()
        #expect(board.firstSteps.map(\.id) == ["accounts", "claudeCode", "panes", "login"])
        mac.facts.connection = .connected
        mac.facts.accounts = [AccountFact(id: AccountID("W"), name: "Work", provider: "Anthropic", signedIn: true)]
        await board.refresh()
        #expect(board.firstSteps.map(\.id) == ["panes", "login"])
        #expect(board.lines?.count == 6)
    }

    @Test("Closed first steps stay closed: the next launch reads the same defaults and shows none, while Settings keeps every line")
    func closedStaysClosed() async {
        let domain = Domain()
        defer { domain.remove() }
        let first = Self.board(domain.defaults, Presses(), Mac(Self.firstLaunch))
        await first.refresh()
        first.closeFirstSteps()
        #expect(first.firstSteps.isEmpty)

        let next = Self.board(domain.defaults, Presses(), Mac(Self.firstLaunch))
        await next.refresh()
        #expect(next.firstStepsAreOver)
        #expect(next.firstSteps.isEmpty)
        #expect(next.lines?.filter { $0.state == .needsYou }.count == 3)
    }

    @Test("When no step waits, the first steps are over, and a part that later needs the person shows in Settings, not as a first step")
    func overWhenDone() async {
        let domain = Domain()
        defer { domain.remove() }
        let mac = Mac(Self.firstLaunch)
        mac.facts.accounts = [AccountFact(id: AccountID("W"), name: "Work", provider: "Anthropic", signedIn: true)]
        (mac.facts.connection, mac.facts.panesAreAllowed, mac.facts.login) = (.connected, true, .on)
        let board = Self.board(domain.defaults, Presses(), mac)
        await board.refresh()
        #expect(board.firstStepsAreOver)
        mac.facts.connection = .elsewhere("/Applications/QotaFolio.app")
        await board.refresh()
        #expect(board.firstSteps.isEmpty)
        #expect(board.lines?.first { $0.part == .claudeCode }?.state == .needsYou)
    }

    @Test("Each button does its line's action, and an account's Sign In is that account's, though another has its name")
    func eachButton() async {
        let domain = Domain()
        defer { domain.remove() }
        let presses = Presses()
        let mac = Mac(Self.firstLaunch)
        let board = Self.board(domain.defaults, presses, mac)

        /// Presses the button of every line that has one, and gives what each press did, by the line's id.
        func pressAll() async -> [String] {
            await board.refresh()
            var did: [String] = []
            for line in board.lines ?? [] where line.step?.action != nil {
                presses.all = []
                await board.press(line)
                did.append("\(line.id): \(presses.all.joined(separator: ", "))")
            }
            return did
        }

        #expect(await pressAll() == [
            "accounts: addAccount", "claudeCode: connectClaudeCode", "panes: allowPanes", "login: openAtLogin",
        ])
        mac.facts.accounts = [
            AccountFact(id: AccountID("H1"), name: "Home", provider: "Anthropic", signedIn: false),
            AccountFact(id: AccountID("H2"), name: "Home", provider: "Anthropic", signedIn: false),
        ]
        (mac.facts.deckIsOn, mac.facts.login) = (false, .waitingForApproval)
        mac.facts.sessions = SessionsFact(count: 1, onUnknownAccount: 1, withoutWeek: 0)
        mac.facts.connection = .elsewhere("/Applications/QotaFolio.app")
        #expect(await pressAll() == [
            "accounts.H1: signIn H1", "accounts.H2: signIn H2", "claudeCode: connectClaudeCode", "deck: turnDeckOn", "panes: allowPanes",
            "login: openLoginItemsSettings", "sessions: addAccount",
        ])
    }

    @Test("Updates switched off offers its button, which turns updates on, and the line is no first step")
    func updatesButton() async throws {
        let domain = Domain()
        defer { domain.remove() }
        let presses = Presses()
        var facts = Self.firstLaunch
        facts.accounts = [AccountFact(id: AccountID("W"), name: "Work", provider: "Anthropic", signedIn: true)]
        (facts.connection, facts.panesAreAllowed, facts.login, facts.updating) = (.connected, true, .on, .off)
        let board = Self.board(domain.defaults, presses, Mac(facts))
        await board.refresh()
        #expect(board.firstSteps.isEmpty)
        let line = try #require(board.lines?.first { $0.part == .updates })
        #expect(line.step?.action?.label == "Turn On")
        await board.press(line)
        #expect(presses.all == ["updateAutomatically"])
    }

    @Test("A step with no button does nothing when it is pressed")
    func noButton() async {
        let domain = Domain()
        defer { domain.remove() }
        let presses = Presses()
        let mac = Mac(Self.firstLaunch)
        mac.facts.connection = .taken
        let board = Self.board(domain.defaults, presses, mac)
        await board.refresh()
        let taken = board.firstSteps.first { $0.part == .claudeCode }
        #expect(taken?.step?.action == nil)
        if let taken { await board.press(taken) }
        #expect(presses.all.isEmpty)
    }
}
