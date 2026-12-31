import Kit
@testable import QotaFolioKit
import Testing

/// `AccountPresses` beside the code that the panel and Settings still run, on the same lists: they must come to the same end
/// before the places call the one in place of the other. When the panel calls it, what is compared here is gone, and this file
/// goes with it.
@MainActor
@Suite("The panel's own actions, beside the ones written once")
struct PanelsOwnActionsTests {
    typealias Presses = AccountPressesTests

    static func panel(_ bench: SignInBench, _ hidden: Presses.Hidden) -> AccountListView {
        AccountListView(catalog: bench.catalog, store: bench.store, addFlow: bench.coordinator, visibility: hidden)
    }

    /// Four accounts, each set of them hidden, each visible one let go over each gap. With none hidden this is Settings too,
    /// whose own code is `reorderedIDs` on the whole list.
    @Test("Every move leaves the order that the panel's code leaves, and Settings' code when nothing is hidden")
    func moves() async throws {
        let ids = [Presses.work, Presses.home, Presses.spare, Presses.stranger]
        let bench = try await SignInBench(holding: ids.enumerated().map { Presses.account($1, "Account \($0)", order: $0) })
        // An account that is not in the list, so that the panel's code writes the order and speaks no sentence.
        let nobody = Presses.account(AccountID("00000000-0000-4000-8000-00000000000E"), "Nobody", order: 0)
        for hiding in 0..<16 {
            let hidden = Presses.Hidden(Set(ids.enumerated().filter { hiding & (1 << $0.offset) != 0 }.map(\.element)))
            let shown = ids.filter(hidden.isVisible)
            let (panel, presses) = (Self.panel(bench, hidden), Presses.presses(bench, hidden: hidden))
            for id in shown {
                for gap in -1...(shown.count + 1) {
                    let visible = reorderedIDs(shown, moving: id, toGap: gap)
                    if visible != shown { panel.commitVisibleReorder(visible, movedAccount: nobody) }
                    let today = bench.catalog.accounts.map(\.id)
                    bench.catalog.reorder(ids)

                    let move = presses.move(id, .toGap(gap), among: shown)
                    #expect((move?.order ?? ids) == today, "\(id) over gap \(gap), with \(hidden.ids) hidden")
                    #expect((move == nil) == (today == ids))
                    if hidden.ids.isEmpty { #expect((move?.order ?? ids) == reorderedIDs(ids, moving: id, toGap: gap)) }
                }
            }
        }
        await bench.quit()
    }

    /// An empty name is not here: the panel's Save is dimmed for it.
    @Test("A rename ends as the panel's code ends it", arguments: ["Office", "  Office ", "Work", " Work "], [false, true])
    func renames(_ name: String, isUnreadable: Bool) async throws {
        var ends: [(names: [String], sentence: String?)] = []
        for isPanel in [true, false] {
            let bench = try await Presses.three()
            if isUnreadable { try await Presses.put(.anUnreadableList, before: bench) }
            let work = try bench.account(Presses.work)
            let sentence: String? = if isPanel {
                Self.panel(bench, Presses.Hidden()).renameAccount(work, to: name).map(accountRenameRefusalReason)
            } else if case .refused(let sentence) = Presses.presses(bench).rename(work, to: name) {
                sentence
            } else {
                nil
            }
            ends.append((bench.catalog.accounts.map(\.name), sentence))
            await bench.quit()
        }
        #expect(ends[0] == ends[1])
    }

    @Test("The question of a removal and its promise are the ones that both places ask with")
    func theRemovalsWords() async throws {
        let work = Presses.account(Presses.work, "Work", order: 0)
        #expect(AccountActionWords.removalQuestion(work) == RemoveConfirmation.question(work))
        #expect(AccountActionWords.removalPromise == RemoveConfirmation.promise)
    }
}
