import Kit
@testable import QotaFolioKit
import Testing

/// What a person meets after a press, in each of the two places: the panel, whose question stays open when it is refused, and
/// a row of Settings, whose dialog is closed by then. The presses are real, on the real list, and the sentences are written by
/// hand as the two places say them in version 1.31.0.
@MainActor
@Suite("What the panel's question and a row of Settings do with an answer")
struct AccountAnswersTests {
    typealias Presses = AccountPressesTests

    static let unreadable = "QotaFolio cannot read your account list right now. The name was not changed."

    // MARK: - The panel

    /// The panel after he chose Rename… on Work, typed a name and pressed Save.
    static func panel(saving name: String, _ bench: SignInBench) -> AccountPromptState {
        let panel = AccountPromptState()
        panel.ask(.rename(Presses.work))
        panel.answered(Presses.presses(bench).rename(Presses.work, to: name).refusal)
        return panel
    }

    @Test("The panel's question closes when the name is saved, and when it was the same", arguments: ["Office", "Work", " Work "])
    func saved(_ name: String) async throws {
        let bench = try await Presses.three()
        let panel = Self.panel(saving: name, bench)
        #expect(panel.prompt == nil && panel.refusalReason == nil)
        await bench.quit()
    }

    @Test("When the account got another name under the panel's question, saving that name writes nothing and saving the old one writes it",
          arguments: [("Office", AccountPresses.Renaming.nothingToDo), ("Work", .renamed(to: "Work"))])
    func renamedUnderTheQuestion(_ name: String, _ expected: AccountPresses.Renaming) async throws {
        let bench = try await Presses.three()
        let panel = AccountPromptState()
        panel.ask(.rename(Presses.work))
        bench.catalog.rename(Presses.work, to: "Office")
        let answer = Presses.presses(bench).rename(Presses.work, to: name)
        panel.answered(answer.refusal)
        #expect(answer == expected && panel.prompt == nil)
        #expect(try bench.account(Presses.work).name == name)
        await bench.quit()
    }

    @Test("A refused Save leaves the panel's question open with the reason, until he asks another")
    func notSaved() async throws {
        let bench = try await Presses.three()
        try await Presses.put(.anUnreadableList, before: bench)
        let panel = Self.panel(saving: "Office", bench)
        #expect(panel.prompt == .rename(Presses.work) && panel.refusalReason == Self.unreadable)
        panel.ask(.remove(Presses.work))
        #expect(panel.prompt == .remove(Presses.work) && panel.refusalReason == nil)
        await bench.quit()
    }

    @Test("Remove closes the panel's question, and a refused one leaves it open with the reason")
    func removed() async throws {
        let bench = try await Presses.three()
        let panel = AccountPromptState()
        panel.ask(.remove(Presses.home))
        panel.answered(Presses.presses(bench).remove(Presses.home))
        #expect(panel.prompt == nil && panel.refusalReason == nil)
        try await Presses.put(.theQuit, before: bench)
        panel.ask(.remove(Presses.work))
        panel.answered(Presses.presses(bench).remove(Presses.work))
        #expect(panel.prompt == .remove(Presses.work))
        #expect(panel.refusalReason == "This account was not removed. QotaFolio is finishing quitting, and nothing is being deleted.")
        await bench.quit()
    }

    /// The panel left the screen between the press and its answer.
    @Test("A refusal with no question on the panel is kept for no later one")
    func nobodyAsked() {
        let panel = AccountPromptState()
        panel.answered(Self.unreadable)
        #expect(panel.refusalReason == nil)
    }

    @Test("A card says why its own Reconnect did not start, until one starts or the panel leaves the screen")
    func reconnect() async throws {
        let bench = try await Presses.three()
        try await Presses.put(.aSignIn, before: bench)
        let panel = AccountPromptState()
        let refusal = "Reconnecting did not start. QotaFolio was already signing in to an account."
        panel.reconnectAnswered(Presses.presses(bench).reconnect(Presses.work), for: Presses.work)
        #expect(panel.reconnectRefusalReason(for: Presses.work) == refusal && panel.reconnectRefusalReason(for: Presses.home) == nil)
        panel.reconnectAnswered(nil, for: Presses.home)
        #expect(panel.reconnectRefusalReason(for: Presses.work) == nil)

        panel.reconnectAnswered(refusal, for: Presses.work)
        panel.clear()
        #expect(panel.reconnectRefusalReason(for: Presses.work) == nil)
        await bench.quit()
    }

    @Test("A question about an account that left the list, or that the panel does not show, is gone")
    func prompted() async throws {
        let bench = try await Presses.three()
        let shown = bench.catalog.accounts.filter { $0.id != Presses.spare }
        #expect(promptedAccount(.rename(Presses.home), in: shown)?.name == "Home")
        #expect(promptedAccount(.remove(Presses.spare), in: shown) == nil && promptedAccount(nil, in: shown) == nil)
        await bench.quit()
    }

    // MARK: - A row of Settings

    @Test("Settings says a new name aloud, and the row has nothing to say")
    func rowRenamed() async throws {
        let bench = try await Presses.three()
        var row = AccountRowAnswer()
        #expect(row.renamed(Presses.presses(bench).rename(Presses.work, from: "Work", to: " Office "), for: Presses.work) == "Renamed to Office")
        #expect(row.refusalReason(for: Presses.work) == nil)
        await bench.quit()
    }

    /// The dialog of Settings takes an empty name and does nothing with it. The panel dims its Save instead.
    @Test("In Settings a refused rename's reason stands in its own row and is said, and an empty or the same name leaves it there in silence")
    func rowRefused() async throws {
        let bench = try await Presses.three()
        try await Presses.put(.anUnreadableList, before: bench)
        var row = AccountRowAnswer()
        #expect(row.renamed(Presses.presses(bench).rename(Presses.work, from: "Work", to: "Office"), for: Presses.work) == Self.unreadable)
        #expect(row.refusalReason(for: Presses.work) == Self.unreadable && row.refusalReason(for: Presses.home) == nil)
        for name in ["", "   ", "Work"] {
            #expect(row.renamed(Presses.presses(bench).rename(Presses.work, from: "Work", to: name), for: Presses.work) == nil)
            #expect(row.refusalReason(for: Presses.work) == Self.unreadable)
        }
        await bench.quit()
    }

    @Test("In Settings a reason stands until the next rename, sign-in or removal that does something or is refused, or until the person leaves the tab")
    func rowAnswered() async throws {
        let bench = try await Presses.three()
        let gone = "This account is no longer in your list."
        var row = AccountRowAnswer()
        #expect(row.answered(Presses.presses(bench).remove(Presses.stranger), for: Presses.stranger) == gone)
        #expect(row.answered(Presses.presses(bench).remove(Presses.home), for: Presses.home) == nil)
        #expect(row == AccountRowAnswer())

        #expect(row.answered(gone, for: Presses.stranger) == gone)
        #expect(row.renamed(Presses.presses(bench).rename(Presses.work, from: "Work", to: "Office"), for: Presses.work) == "Renamed to Office")
        #expect(row.refusalReason(for: Presses.stranger) == nil)

        #expect(row.answered(gone, for: Presses.stranger) == gone)
        #expect(row.answered("Another.", for: Presses.work) == "Another.")
        #expect(row.refusalReason(for: Presses.stranger) == nil && row.refusalReason(for: Presses.work) == "Another.")
        row.clear()
        #expect(row.refusalReason(for: Presses.work) == nil)
        await bench.quit()
    }
}
