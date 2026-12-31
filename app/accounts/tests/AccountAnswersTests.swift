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
    static func panel(saving name: String, _ bench: SignInBench) throws -> AccountPromptState {
        let panel = AccountPromptState()
        panel.ask(.rename(Presses.work))
        panel.answered(Presses.presses(bench).rename(try bench.account(Presses.work), to: name).refusal)
        return panel
    }

    @Test("The panel's question closes when the name is saved, and when it was the same", arguments: ["Office", "Work", " Work "])
    func saved(_ name: String) async throws {
        let bench = try await Presses.three()
        let panel = try Self.panel(saving: name, bench)
        #expect(panel.prompt == nil && panel.refusalReason == nil)
        await bench.quit()
    }

    @Test("A refused Save leaves the panel's question open with the reason, until he asks another")
    func notSaved() async throws {
        let bench = try await Presses.three()
        try await Presses.put(.anUnreadableList, before: bench)
        let panel = try Self.panel(saving: "Office", bench)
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
}
