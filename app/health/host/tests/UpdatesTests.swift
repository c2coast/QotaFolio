import Foundation
import Health
import Kit
@testable import QotaFolioKit
import Testing

/// What a person sees of updates in Settings' Health tab, and what its button does: the board, the host and the
/// updater wired as the app wires them, the line from `updating()` and "Turn On" to `isAutomatic = true`. The updater's
/// Sparkle half cannot run in a test, so the updater here is the half that keeps the value, `UpdaterState`, read at a
/// moment of the test's own. The words are written by hand.
@MainActor
struct UpdatesTests {
    /// The updater less Sparkle: the switch writes the state, and the value is the state's at the test's moment.
    final class HandUpdater {
        var state: UpdaterState
        var now = Date(timeIntervalSinceReferenceDate: 0)

        init(_ state: UpdaterState) {
            self.state = state
        }

        var isAutomatic: Bool {
            get { state.automatic }
            set { state.automatic = newValue }
        }

        func updating() -> Updating {
            state.updating(at: now)
        }
    }

    let folder = FileManager.default.temporaryDirectory.appending(path: "UpdatesTests-\(UUID().uuidString)")

    /// The board as the app makes it: the host reads `updating()`, and the line's button sets `isAutomatic`.
    func board(_ updater: HandUpdater?) -> HealthBoard {
        let host = HealthHost(
            version: "1.14.0", accounts: { [] }, newestReadings: { [] }, refusal: { _ in nil }, deckIsOn: { true },
            claudeCode: { nil }, updating: { updater?.updating() }, login: { nil }, panesAreAllowed: { true }, paneNames: ["Accessibility"]
        )
        let actions = HealthActions(addAccount: {}, signIn: { _ in }, connectClaudeCode: {}, turnDeckOn: {}, allowPanes: {},
                                    updateAutomatically: { updater?.isAutomatic = true }, openAtLogin: {}, openLoginItemsSettings: {})
        return HealthBoard(defaults: UserDefaults(suiteName: folder.appending(path: "preferences").path)!, actions: actions,
                           read: { host.lines(weeks: []) })
    }

    func updates(_ board: HealthBoard) -> HealthLine? {
        board.lines?.first { $0.part == .updates }
    }

    @Test("Switched off, the line says so with Turn On, and a press switches the updater on, so the line says it updates by itself")
    func turnOn() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let updater = HandUpdater(UpdaterState(readOnly: false, automatic: false))
        let board = board(updater)
        await board.refresh()
        let off = try #require(updates(board))
        #expect(off.state == .off)
        #expect(off.says == "QotaFolio does not update itself.")
        #expect(off.step?.action?.label == "Turn On")
        #expect(!board.firstSteps.contains { $0.part == .updates })

        await board.press(off)
        #expect(updater.isAutomatic)
        let on = try #require(updates(board))
        #expect(on.state == .ok)
        #expect(on.says == "QotaFolio looks for a new version every hour and installs it by itself.")
        #expect(on.step == nil)
    }

    @Test("Looks that fail say nothing for a day, and then the line says the updater's last words, until a look works")
    func failing() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let updater = HandUpdater(UpdaterState(readOnly: false, automatic: true))
        let start = updater.now
        updater.state.looked(failing: "The request timed out.", at: start)
        updater.state.looked(failing: "The network connection was lost", at: start.addingTimeInterval(3_600))
        let board = board(updater)

        updater.now = start.addingTimeInterval(23 * 3_600)
        await board.refresh()
        #expect(updates(board)?.state == .ok)

        updater.now = start.addingTimeInterval(25 * 3_600)
        await board.refresh()
        let failing = try #require(updates(board))
        #expect(failing.state == .broken)
        #expect(failing.says == #"QotaFolio cannot look for a new version. The updater said: "The network connection was lost"."#)
        #expect(failing.step?.words == "If this goes on, download QotaFolio again to get future versions.")
        #expect(failing.step?.action == nil)

        updater.state.looked(failing: nil, at: updater.now)
        await board.refresh()
        #expect(updates(board)?.state == .ok)
    }

    @Test("A copy from a disk image says so with the switch off too, and its step is words with no button")
    func readOnly() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let board = board(HandUpdater(UpdaterState(readOnly: true, automatic: false)))
        await board.refresh()
        let line = try #require(updates(board))
        #expect(line.state == .needsYou)
        #expect(line.says == "QotaFolio is running from a disk image or from its download folder, not from the Applications folder, so it cannot update itself.")
        #expect(line.step?.words == "Quit QotaFolio, move it to the Applications folder, and open it from there.")
        #expect(line.step?.action == nil)
    }

    @Test("A build with no updater, a development build or a lane, has no line for updates")
    func noUpdater() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let board = board(nil)
        await board.refresh()
        #expect(board.lines?.map(\.id) == ["accounts", "deck", "panes", "sessions"])
    }
}
