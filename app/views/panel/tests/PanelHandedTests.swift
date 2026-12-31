@testable import QotaFolioKit
import SwiftUI
import Testing

/// What the panel's root hands to its content. The environment gives the content an action that does nothing where none was handed
/// over, so a press on Quit or Settings would then do nothing and say nothing, and a pointer that is always at one place, which
/// the list's ring would take for one that lies still. The real root is laid out with no window.
@Suite("What the panel's content is handed")
@MainActor struct PanelHandedTests {
    final class Called { var quit = false, settings = false, pointer: CGPoint? }

    private struct Presses: View {
        @Environment(\.quitQotaFolio) private var quit
        @Environment(\.openQotaFolioSettings) private var openSettings
        @Environment(\.pointerOnScreen) private var pointer
        let called: Called

        var body: some View {
            Color.clear.onAppear {
                quit()
                openSettings()
                called.pointer = pointer()
            }
        }
    }

    @Test("The panel's content has the quit, the way to Settings and the pointer's place that the root was given")
    func handed() async throws {
        let folder = Scratch.place("handed")
        defer { try? FileManager.default.removeItem(at: folder) }
        let accounts = HeldAccounts(0), density = CardDensityChoice(defaults: UserDefaults(suiteName: folder.appending(path: "preferences").path)!)
        let called = Called()
        let host = NSHostingView(rootView: PanelRoot(catalog: accounts, store: accounts, addFlow: accounts, accountPrompt: AccountPromptState(), cardDensity: density,
                                                     ceiling: SlabCeiling(), openSettings: { called.settings = true }, quit: { called.quit = true },
                                                     pointer: { CGPoint(x: 1340, y: 875) }) { _, _, _ in Presses(called: called) })
        host.frame = CGRect(x: 0, y: 0, width: 472, height: 768)
        _ = try await settled(host, { _ in [called.quit, called.settings] }, when: { $0 == [true, true] })
        #expect(called.quit, "The content's quit is not the one the root was given.")
        #expect(called.settings, "The content's way to Settings is not the one the root was given.")
        #expect(called.pointer == CGPoint(x: 1340, y: 875), "The content's pointer is not where the root was told that it is.")
    }
}
