import Foundation
import QotaFolioCore
@testable import QotaFolioKit
import Synchronization
import Testing

/// The player as the real wiring meets it: requests in, answers out, in the order the recording gives.
struct PlayerTests {
    @Test func `each account takes its own answers in order, and the last answers every request after it`() async {
        let player = Player(recording: Script.two(work: [Script.reply("a"), .reply(status: 429, headers: ["Retry-After": "60"], body: Data()), Script.reply("b")],
                                                  home: [Script.reply("home")]), say: { _ in })
        var said: [String] = []
        for token in ["work.access", "work.access", "home.access", "work.access", "work.access", "home.access"] {
            said.append(await Script.outcome(player.start(Script.usage(token: token), maxResponseBytes: 1 << 20)))
        }
        #expect(said == ["200 a", "429", "200 home", "200 b", "200 b", "200 home"])
        #expect(player.unanswered.isEmpty)
    }

    @Test func `a request that names no account takes the sign-in's answers`() async {
        let player = Player(recording: Script.two(work: [Script.reply("work")], home: [], signIn: [.anthropicUsage: [Script.reply("newcomer")]]),
                            say: { _ in })
        let outcome = await Script.outcome(player.start(Script.usage(token: "someone.else"), maxResponseBytes: 1 << 20))
        #expect(outcome == "200 newcomer")
    }

    @Test func `a request the recording has no answer for fails as an unreachable server, and is said by name`() async {
        let heard = Heard()
        let player = Player(recording: Script.two(work: [Script.reply("work")], home: []), say: heard.say)
        let outcome = await Script.outcome(player.start(Script.usage(token: "home.access"), maxResponseBytes: 1 << 20))
        #expect(outcome == "failure resourceUnavailable")
        #expect(player.unanswered == [Player.Unanswered(caller: .account("home"), endpoint: .anthropicUsage)])
        #expect(heard.lines == ["QF_UNANSWERED home anthropic.usage: the recording has no answer for it"])
    }

    @Test func `an error, a redirect and a body past the limit fail as the URLSession transport fails them`() async {
        let player = Player(recording: Script.two(
            work: [.failure(.timedOut), .reply(status: 302, headers: ["Location": "https://example.com"], body: Data()), Script.reply("twelve bytes")],
            home: [.failure(.invalidResponse)]), say: { _ in })
        var said: [String] = []
        for token in ["work.access", "work.access", "work.access", "home.access"] {
            said.append(await Script.outcome(player.start(Script.usage(token: token), maxResponseBytes: 8)))
        }
        #expect(said == ["failure timedOut", "redirect 302", "too large 8", "failure invalid"])
    }

    @Test func `a hold never answers, and ends when it is cancelled`() async {
        let player = Player(recording: Script.two(work: [.hold], home: [Script.reply("home")]), say: { _ in })
        let held = player.start(Script.usage(token: "work.access"), maxResponseBytes: 1 << 20)
        // Another account is answered while the hold waits.
        #expect(await Script.outcome(player.start(Script.usage(token: "home.access"), maxResponseBytes: 1 << 20)) == "200 home")
        #expect(Script.describe(await held.cancelAndDrain()) == "cancelled")
    }

    @Test func `the tokens a renewed sign-in hands out are the account's from then on`() async {
        let rotation = #"{"access_token":"work.access.2","refresh_token":"work.refresh.2","expires_in":28800}"#
        var work = Script.account("work", [Script.reply("first"), Script.reply("second")])
        work = Recording.Account(name: work.name, provider: work.provider, hidden: false, signIn: work.signIn, history: [],
                                 answers: work.answers.merging([.anthropicToken: [.reply(status: 200, headers: [:], body: Data(rotation.utf8))]]) { $1 })
        let player = Player(recording: Recording(name: "rotation", moment: Script.moment, zone: Script.zone, accounts: [work], unnamedSignIns: [],
                                                      legacyFiles: Script.noFiles, signInAnswers: [:]),
                            say: { _ in })
        var refresh = URLRequest(url: URL(string: "https://platform.claude.com/v1/oauth/token")!)
        refresh.httpMethod = "POST"
        refresh.httpBody = Data(#"{"grant_type":"refresh_token","refresh_token":"work.refresh"}"#.utf8)
        #expect(await Script.outcome(player.start(refresh, maxResponseBytes: 1 << 20)).hasPrefix("200 "))
        #expect(await Script.outcome(player.start(Script.usage(token: "work.access.2"), maxResponseBytes: 1 << 20)) == "200 first")
    }
}

/// Recordings and requests made for the player's tests.
enum Script {
    /// Thu 26 Nov 2026 19:05 UTC: 9,460 days, 19 hours and 5 minutes after 1 January 2001.
    static let moment = Date(timeIntervalSinceReferenceDate: 817_412_700)
    static let zone = TimeZone(identifier: "America/New_York")!
    /// A folder of 1.0.0's files that is not there: a Mac 1.0.0 never ran on.
    static let noFiles = FileManager.default.temporaryDirectory.appending(path: "no-legacy-files", directoryHint: .isDirectory)

    static func reply(_ text: String) -> Player.Answer {
        .reply(status: 200, headers: [:], body: Data(text.utf8))
    }

    static func account(_ name: String, _ usage: [Player.Answer]) -> Recording.Account {
        Recording.Account(
            name: name, provider: .anthropic, hidden: false,
            signIn: Recording.SignIn(access: "\(name).access", refresh: "\(name).refresh", account: nil, received: moment, expires: nil),
            history: [], answers: usage.isEmpty ? [:] : [.anthropicUsage: usage])
    }

    static func two(work: [Player.Answer], home: [Player.Answer], signIn: [ProviderTransportEndpoint: [Player.Answer]] = [:]) -> Recording {
        Recording(name: "script", moment: moment, zone: zone, accounts: [account("work", work), account("home", home)], unnamedSignIns: [],
                  legacyFiles: noFiles, signInAnswers: signIn)
    }

    static func usage(token: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    static func outcome(_ request: CancellableHTTPRequest) async -> String {
        describe(await request.result())
    }

    static func describe(_ result: CancellableHTTPResult) -> String {
        switch result {
        case .response(let body, let response):
            response.statusCode == 200 ? "200 \(String(decoding: body, as: UTF8.self))" : "\(response.statusCode)"
        case .failure(.transport(let error)):
            switch error.code {
            case .timedOut: "failure timedOut"
            case .resourceUnavailable: "failure resourceUnavailable"
            default: "failure \(error.code.rawValue)"
            }
        case .failure(.invalidResponse): "failure invalid"
        case .failure(.redirectNotFollowed(let status)): "redirect \(status)"
        case .failure(.responseTooLarge(let limit)): "too large \(limit)"
        case .cancelled: "cancelled"
        }
    }
}

/// What the player said, a line each.
final class Heard: Sendable {
    private let heard = Mutex<[String]>([])

    var lines: [String] { heard.withLock { $0 } }

    var say: @Sendable (String) -> Void {
        { line in self.heard.withLock { $0.append(line) } }
    }
}
