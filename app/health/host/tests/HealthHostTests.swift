import Foundation
import Health
import Hub
import Kit
import QotaFolioCore
@testable import QotaFolioKit
import Testing

/// The app's side of the Health list: where it reads each fact, and the text that `qota doctor` gets through the app's
/// hub. Nothing here reads a permission: the host is handed closures, as the app hands it the real ones.
@MainActor
@Suite("The app's side of the Health list")
struct HealthHostTests {
    nonisolated static let work = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000E1")!)
    nonisolated static let home = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000E2")!)

    static func config(_ id: QotaFolioModel.AccountID, _ name: String, _ state: AccountAuthorizationState, _ order: Int) -> AccountConfig {
        AccountConfig(id: id, name: name, provider: .anthropic, credentialReference: CredentialReference(accountID: id), displayOrder: order, authorizationState: state)
    }

    /// Work signed in and Home refused, the Deck off, the panes not allowed, a login item waiting, and Claude Code not connected.
    static func host(refusal: @escaping @MainActor (QotaFolioModel.AccountID) -> String? = { _ in nil }) -> HealthHost {
        HealthHost(
            version: "1.12.0",
            accounts: { [config(work, "Work", .connected, 0), config(home, "Home", .needsReauthentication(failedRevision: nil), 1)] },
            newestReadings: { [] },
            refusal: refusal,
            deckIsOn: { false },
            claudeCode: { (.notConnected, nil) },
            updating: { nil },
            login: { .waitingForApproval },
            panesAreAllowed: { false },
            paneNames: ["Accessibility"]
        )
    }

    @Test("The facts are each account as the app keeps it, the refusal of an account that needs sign-in only, and the sessions' weeks")
    func facts() {
        var asked: [QotaFolioModel.AccountID] = []
        let host = Self.host(refusal: { asked.append($0); return "Refresh token not found or invalid" })
        let week = SessionWeek.resets(ResetTime(Date(timeIntervalSince1970: 1_797_156_000)))
        let facts = host.facts(weeks: [week, .noWeek])
        #expect(facts.accounts == [
            AccountFact(id: Kit.AccountID("00000000-0000-4000-8000-0000000000E1"), name: "Work", provider: "Anthropic", signedIn: true),
            AccountFact(id: Kit.AccountID("00000000-0000-4000-8000-0000000000E2"), name: "Home", provider: "Anthropic", signedIn: false,
                        reason: "Refresh token not found or invalid"),
        ])
        #expect(asked == [Self.home])
        #expect(facts.sessions == SessionsFact(count: 2, onUnknownAccount: 1, withoutWeek: 1))
        #expect(facts.connection == .notConnected)
        #expect(facts.login == .waitingForApproval)
        #expect([facts.deckIsOn, facts.panesAreAllowed] == [false, false])
    }

    @Test("The host reads whether QotaFolio updates itself where the app keeps it, and a build with no updater has no line for it")
    func updating() {
        func host(_ updating: Updating?) -> HealthHost {
            HealthHost(
                version: "1.12.0", accounts: { [] }, newestReadings: { [] }, refusal: { _ in nil }, deckIsOn: { true },
                claudeCode: { nil }, updating: { updating }, login: { nil }, panesAreAllowed: { true }, paneNames: ["Accessibility"]
            )
        }
        #expect(host(.off).facts(weeks: []).updating == .off)
        #expect(host(.off).lines(weeks: []).map(\.id) == ["accounts", "deck", "panes", "updates", "sessions"])
        #expect(host(nil).facts(weeks: []).updating == nil)
        #expect(host(nil).lines(weeks: []).map(\.id) == ["accounts", "deck", "panes", "sessions"])
    }

    @Test("A text that is one list: the app's line, then each part, in the order of the parts")
    func text() {
        #expect(Self.host().text(weeks: []) == """
            ok         QotaFolio: QotaFolio 1.12.0 is running.
            ok         Account Work: Work is signed in.
            broken     Account Home: Home needs sign-in.
                       Step: Sign in to Home again from QotaFolio's panel.
            needs you  Claude Code: Claude Code is not connected to QotaFolio.
                       Step: Press Connect Claude Code in QotaFolio's Settings. After you connect, type /reload-plugins in any Claude Code session that is already open.
            off        The Deck: The Deck is off by default.
                       Step: Turn on Show the Deck over iTerm2 in QotaFolio's Settings.
            needs you  Reading iTerm2's panes: QotaFolio is not allowed to read iTerm2's panes, so the Deck sits over the window, not on the agents' rows.
                       Step: Press Allow… beside Reading iTerm2's panes in QotaFolio's Settings. Turn QotaFolio on in System Settings, under Accessibility. If it is on already, remove it with the minus button, then press Allow… again.
            needs you  Open at login: macOS is waiting for you to approve QotaFolio in Login Items.
                       Step: Open System Settings, go to General, then Login Items, and turn QotaFolio on.
            ok         Sessions: No Claude Code session is at work.

            3 steps wait for you. 1 part stopped working.

            """)
    }

    @Test("qota doctor's ask reaches the host on the main actor, through the app's hub, and the answer is the host's text", .timeLimit(.minutes(1)))
    func throughTheHub() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "apphealth-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let socket = folder.appending(path: "h.sock")
        let host = Self.host()
        let hub = AppHub(socket: socket, subsystem: "net.c2coast.QotaFolio.tests", spent: { _ in }, health: { host.text(weeks: $0) })
        hub.start()
        // The ask blocks until the main actor answers, so it runs off the main actor. The hub listens a moment after
        // its start, so a refused ask is asked again until it is heard; the test's time limit means hung.
        var heard = await Task.detached { Hub.askHealth(socket) }.value
        while heard == .notRunning {
            try await Task.sleep(for: .milliseconds(10))
            heard = await Task.detached { Hub.askHealth(socket) }.value
        }
        #expect(heard == .answer(status: 200, text: host.text(weeks: [])))
        await hub.stop()
    }
}
