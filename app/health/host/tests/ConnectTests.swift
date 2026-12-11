import Foundation
import Health
import Kit
import QotaFolioCore
import Testing

/// What a person sees when he presses Connect Claude Code: the board, the host and the connection wired as
/// `AppContainer` wires them, on a home folder and an app of the test's own. The words are written by hand.
@MainActor
struct ConnectTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "ConnectTests-\(UUID().uuidString)")
    var home: URL { root.appending(path: "home") }
    var app: URL { root.appending(path: "Applications/QotaFolio.app") }
    var link: URL { home.appending(path: ".claude/skills/qotafolio") }
    let domain = "connect-tests-\(UUID().uuidString)"

    init() throws {
        try FileManager.default.createDirectory(at: home.appending(path: ".claude"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: app.appending(path: "Contents/Resources/Plugin"), withIntermediateDirectories: true)
    }

    func clean() {
        try? FileManager.default.removeItem(at: root)
        UserDefaults().removePersistentDomain(forName: domain)
    }

    /// The board with the connection's press and reading attached, as the app attaches them.
    func board(_ connection: ClaudeCodeConnection?) -> HealthBoard {
        let host = HealthHost(
            version: "1.12.0", accounts: { [] }, newestReadings: { [] }, refusal: { _ in nil }, deckIsOn: { true },
            claudeCode: { connection?.reading() }, login: { nil }, panesAreAllowed: { true }, paneNames: ["Accessibility"]
        )
        let nothing = HealthActions(addAccount: {}, signIn: { _ in }, connectClaudeCode: {}, turnDeckOn: {}, openAccessSettings: {},
                                    openAtLogin: {}, openLoginItemsSettings: {})
        let board = HealthBoard(defaults: UserDefaults(suiteName: domain)!, actions: nothing)
        board.attach(read: { host.lines(weeks: []) }, connectClaudeCode: { connection?.connect() })
        return board
    }

    func claudeCode(_ board: HealthBoard) -> HealthLine? {
        board.lines?.first { $0.part == .claudeCode }
    }

    @Test("A press of Connect makes the link into the app, and the line says connected at once, with no step")
    func pressConnects() async throws {
        defer { clean() }
        let board = board(ClaudeCodeConnection(app: app, home: home))
        await board.refresh()
        let before = try #require(claudeCode(board))
        #expect(before.says == "Claude Code is not connected to QotaFolio.")
        #expect(board.firstSteps.map(\.id) == ["accounts", "claudeCode"])

        await board.press(before)
        let after = try #require(claudeCode(board))
        #expect(after.state == .ok)
        #expect(after.says == "Claude Code is connected to QotaFolio.")
        #expect(after.step == nil)
        #expect(board.firstSteps.map(\.id) == ["accounts"])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == app.appending(path: "Contents/Resources/Plugin").path)
    }

    @Test("A press that cannot make the link says why, keeps the press, and a later press that works clears it")
    func failedPressSaysSo() async throws {
        defer { clean() }
        let skills = home.appending(path: ".claude/skills")
        try FileManager.default.createDirectory(at: skills, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: skills.path)
        let board = board(ClaudeCodeConnection(app: app, home: home))
        await board.refresh()

        await board.press(try #require(claudeCode(board)))
        let failed = try #require(claudeCode(board))
        #expect(failed.state == .needsYou)
        #expect(failed.says == "QotaFolio could not connect Claude Code: Permission denied.")
        #expect(failed.step?.words == "Check that ~/.claude/skills is a folder you can write in, then press it again.")
        #expect(failed.step?.action == .connectClaudeCode)

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: skills.path)
        await board.press(failed)
        #expect(claudeCode(board)?.says == "Claude Code is connected to QotaFolio.")
    }

    @Test("A build that connects nothing has no Claude Code line and no step for it")
    func connectsNothing() async {
        defer { clean() }
        let board = board(nil)
        await board.refresh()
        #expect(claudeCode(board) == nil)
        #expect(board.firstSteps.map(\.id) == ["accounts"])
    }
}
