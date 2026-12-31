import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// What a ChatGPT sign-in reports while its code waits to be typed, on answers written by hand. The app comes forward when
/// the steps say that a person approved, so they have to say it, and only then.
///
/// Each test says what ChatGPT answers to one asking after the other, and to the one asking that comes when the time is up.
/// With none for that one, the time is not up in the test.
@Suite("A ChatGPT sign-in that waits for its code")
@MainActor struct DeviceCodeSignInTests {
    private nonisolated static let approved = PollAnswer.says(200, #"{"authorization_code":"code","code_challenge":"challenge","code_verifier":"verifier"}"#)
    private nonisolated static let notYet = PollAnswer.says(403, #"{"error":{"code":"deviceauth_authorization_pending"}}"#)
    private nonisolated static let waits = "awaitingDeviceCode(userCode: ABCD-EFGH)"

    /// The steps that the flow reports, by name, and why it ended. The grant of a code that was approved is refused, so that
    /// every sign-in here ends in the same way after the steps that are asked about.
    private func plays(_ answers: [PollAnswer], timeIsUp last: PollAnswer? = nil) async -> (steps: [String], failure: OAuthLoginError?) {
        let (reported, answers) = (Reported(), PollAnswers(answers, last))
        let flow = OpenAIOAuthAcquirer(transport: ChatGPT(answers: answers), browser: NoBrowser(), clock: ScriptedClock(answers: answers),
                                       now: { OpenAIRefreshTests.moment }, log: NoLog())
        do {
            _ = try await flow.acquireTokens { reported.steps.append($0.description) }
            return (reported.steps, nil)
        } catch {
            return (reported.steps, error as? OAuthLoginError)
        }
    }

    @Test("He typed the code on his phone while the Mac slept, and the first asking after it woke came before its Wi-Fi: the next one finishes the sign-in")
    func approvedWhileTheMacSlept() async {
        let played = await plays([.outOfReach, Self.approved])
        #expect(played.steps == [Self.waits, "exchanging"])
        #expect(played.failure == .exchangeFailed)
    }

    @Test("He lost his Wi-Fi for a moment, or ChatGPT was in trouble, and then he typed the code: the sign-in finishes",
          arguments: [[.outOfReach, .outOfReach], [.says(500, "{}"), .says(503, "busy")]] as [[PollAnswer]])
    func approvedAfterTrouble(_ trouble: [PollAnswer]) async {
        let played = await plays(trouble + [Self.notYet, Self.approved])
        #expect(played.steps == [Self.waits, "exchanging"])
        #expect(played.failure == .exchangeFailed)
    }

    @Test("He approved in the last seconds, after the last asking: the asking when the time is up finishes the sign-in")
    func approvedInTheLastSeconds() async {
        let played = await plays([Self.notYet], timeIsUp: Self.approved)
        #expect(played.steps == [Self.waits, "exchanging"])
        #expect(played.failure == .exchangeFailed)
    }

    @Test("A code that was approved is reported as finishing, also when the answer that says so cannot be read")
    func approvedUnreadably() async {
        let played = await plays([.says(200, "{}")])
        #expect(played.steps == [Self.waits, "exchanging"])
        #expect(played.failure == .startFailed(.transport))
    }

    @Test("A code that nobody typed runs out of time, and is never reported as finishing, whatever trouble there was",
          arguments: [.says(500, "{}"), .outOfReach, .says(400, "{}"), notYet] as [PollAnswer])
    func nobodyTyped(_ last: PollAnswer) async {
        let played = await plays([.says(500, "{}"), .outOfReach, Self.notYet], timeIsUp: last)
        #expect(played.steps == [Self.waits])
        #expect(played.failure == .deadlineExpired)
    }

    @Test("A page that is not ChatGPT's says nothing of him, so it is not reported as finishing", arguments: ["<html>Sign in to this network</html>", "[]", ""])
    func someoneElsesPage(_ page: String) async {
        let played = await plays([.says(200, page)])
        #expect(played.steps == [Self.waits])
        #expect(played.failure == .startFailed(.transport))
    }
}

@MainActor private final class Reported {
    var steps: [String] = []
}

/// What ChatGPT says when it is asked whether the code was typed.
enum PollAnswer: Sendable {
    case says(Int, String)
    case outOfReach
}

/// The answers that are still to come. The time is up when none is left, if the test says what is answered then.
@MainActor private final class PollAnswers {
    private var coming: [PollAnswer]
    private let last: PollAnswer?
    var areLeft: Bool { !coming.isEmpty }
    var timeIsUp: Bool { coming.isEmpty && last != nil }

    init(_ coming: [PollAnswer], _ last: PollAnswer?) { (self.coming, self.last) = (coming, last) }

    func next() -> PollAnswer? { coming.isEmpty ? last : coming.removeFirst() }
}

private struct ChatGPT: HTTPTransport {
    let answers: PollAnswers

    func send(_ request: URLRequest, maxResponseBytes: Int) async throws -> (Data, HTTPURLResponse) {
        func answer(_ status: Int, _ body: String) -> (Data, HTTPURLResponse) {
            (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        switch request.url?.path() {
        case "/api/accounts/deviceauth/usercode":
            return answer(200, #"{"device_auth_id":"device-1","user_code":"ABCD-EFGH","interval":"5"}"#)
        case "/api/accounts/deviceauth/token":
            guard case .says(let status, let body) = await answers.next() else { throw HTTPTransportError.transport(underlying: URLError(.notConnectedToInternet)) }
            return answer(status, body)
        default:
            return answer(400, "{}")
        }
    }
}

/// The seconds between two askings pass at once while an answer is to come. The fifteen minutes of the code pass when the
/// time is up.
private struct ScriptedClock: MonotonicClock {
    let answers: PollAnswers
    let now = ContinuousClock.now

    func sleep(until deadline: ContinuousClock.Instant) async throws {
        let isTheCodes = deadline - now > .seconds(60)
        while await !(isTheCodes ? answers.timeIsUp : answers.areLeft) { try await Task.sleep(for: .milliseconds(1)) }
    }
}

private struct NoBrowser: BrowserOpening {
    func open(_ url: URL) async -> Bool { true }
}

private struct NoLog: RedactingLog {
    func emit(_ event: DiagEvent) {}
}
