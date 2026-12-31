import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// What a ChatGPT sign-in reports while its code waits to be typed, on answers written by hand. The app comes forward when
/// the steps say that a person approved, so they have to say it, and only then.
@Suite("A ChatGPT sign-in that waits for its code")
struct DeviceCodeSignInTests {
    /// The steps that the flow reports, by name, and why it ended.
    @MainActor private func plays(_ poll: PollAnswer) async -> (steps: [String], failure: OAuthLoginError?) {
        let reported = Reported()
        let flow = OpenAIOAuthAcquirer(transport: ChatGPT(poll: poll), browser: NoBrowser(), clock: QuickClock(),
                                       now: { OpenAIRefreshTests.moment }, log: NoLog())
        do {
            _ = try await flow.acquireTokens { reported.steps.append($0.description) }
            return (reported.steps, nil)
        } catch {
            return (reported.steps, error as? OAuthLoginError)
        }
    }

    @Test("A code that was approved is reported as finishing, also when the answer that says so cannot be read")
    func approvedUnreadably() async {
        let played = await plays(.says(200, "{}"))
        #expect(played.steps == ["awaitingDeviceCode(userCode: ABCD-EFGH)", "exchanging"])
        #expect(played.failure == .startFailed(.transport))
    }

    @Test("A code that nobody typed is never reported as finishing, when ChatGPT is in trouble or out of reach",
          arguments: [PollAnswer.says(500, "{}"), .outOfReach])
    func nobodyTyped(_ poll: PollAnswer) async {
        let played = await plays(poll)
        #expect(played.steps == ["awaitingDeviceCode(userCode: ABCD-EFGH)"])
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

private struct ChatGPT: HTTPTransport {
    let poll: PollAnswer

    func send(_ request: URLRequest, maxResponseBytes: Int) async throws -> (Data, HTTPURLResponse) {
        func answer(_ status: Int, _ body: String) -> (Data, HTTPURLResponse) {
            (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        if request.url?.path() == "/api/accounts/deviceauth/usercode" {
            return answer(200, #"{"device_auth_id":"device-1","user_code":"ABCD-EFGH","interval":"5"}"#)
        }
        switch poll {
        case .says(let status, let body): return answer(status, body)
        case .outOfReach: throw HTTPTransportError.transport(underlying: URLError(.notConnectedToInternet))
        }
    }
}

/// The five seconds between two askings pass at once, and the fifteen minutes of the code never do.
private struct QuickClock: MonotonicClock {
    let now = ContinuousClock.now
    func sleep(until deadline: ContinuousClock.Instant) async throws {
        if deadline - now > .seconds(60) { try await Task.sleep(for: .seconds(3600)) }
    }
}

private struct NoBrowser: BrowserOpening {
    func open(_ url: URL) async -> Bool { true }
}

private struct NoLog: RedactingLog {
    func emit(_ event: DiagEvent) {}
}
