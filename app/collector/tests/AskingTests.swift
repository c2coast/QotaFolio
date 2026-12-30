import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// What one asking does, as the store keeps it: the reading or the reason there is none, what made the
/// app ask, how long it took and the provider's answer. Each server answers in two seconds of the
/// test's clock, which stands still otherwise, so every time here is the moment and those seconds.
@Suite("An asking")
@MainActor
struct AskingTests {
    static let claude = AccountID("00000000-0000-4000-8000-0000000000A1")

    /// `Answers.claude`, read by hand: the session and the week, at the moment the answer came.
    static func claudeReading(at: Date) -> SentReading {
        SentReading(account: claude, at: at, limits: [
            .init(kind: Limit.Kind(model: nil, period: .session), used: 12, resets: Date(timeIntervalSince1970: 1_796_050_800), severity: .normal),
            .init(kind: .week, used: 58, resets: Date(timeIntervalSince1970: 1_796_389_200), severity: .normal),
        ])
    }

    @Test("An answer the parser reads is a reading, kept with the answer, the trigger and the time it took")
    func aReading() async throws {
        let servers = Servers([.anthropicUsage: [.init(200, Answers.claude)]])
        let desk = try await Polls.desk(servers)
        await desk.poll(Polls.claude, .manual)

        let kept = try #require(try await desk.answered().only)
        #expect(kept.asking == Asking(account: Self.claude, at: Polls.moment, trigger: .manual, took: .seconds(2),
                                      outcome: .reading(Self.claudeReading(at: Polls.moment + 2))))
        #expect(kept.answer == Data(Answers.claude.utf8))
        #expect(desk.last(Polls.claude) == .reading(Self.claudeReading(at: Polls.moment + 2)))
    }

    /// `Answers.claude` and `Answers.codex` with an address beside their fields, inside one, and in a deeper object.
    @Test("An answer that holds an email address is kept without it, and reads to the same reading")
    func anAnswerWithAnAddress() async throws {
        let address = #""email":"person@example.com","owner":{"contact":[{"mail":"Ann\nperson\u0040example.com"}]},"#
        let kept = #""email":"[email removed]","owner":{"contact":[{"mail":"Ann\n[email removed]"}]},"#
        func with(_ fields: String, _ answer: String) -> String { "{" + fields + answer.dropFirst() }
        let servers = Servers([.anthropicUsage: [.init(200, with(address, Answers.claude))], .openAIUsage: [.init(200, with(address, Answers.codex))]])
        let desk = try await Polls.desk(servers)
        await desk.poll(Polls.claude, .manual)
        await desk.poll(Polls.codex, .manual)

        let answered = try await desk.answered()
        #expect(answered.map { String(decoding: $0.answer, as: UTF8.self) } == [with(kept, Answers.claude), with(kept, Answers.codex)])
        let codex = SentReading(account: Polls.codex, at: Polls.moment + 4, limits: [
            .init(kind: Limit.Kind(model: nil, period: .session), used: 12, resets: Date(timeIntervalSince1970: 1_796_050_800)),
            .init(kind: .week, used: 40, resets: Date(timeIntervalSince1970: 1_796_389_200)),
        ], plan: "Plus")
        let readings = [Self.claudeReading(at: Polls.moment + 2), codex]
        #expect(answered.map(\.asking.outcome) == readings.map { .reading($0) })
        for (provider, (one, reading)) in zip([Provider.anthropic, .openai], zip(answered, readings)) {
            #expect(try ProviderParts.of(provider).parse(one.answer, reading.account, reading.at) == reading)
        }
    }

    @Test("A refused token is refreshed once and asked with once more, and the asking is the whole flight")
    func aRefusedToken() async throws {
        let rotation = #"{"access_token":"claude-access-2","refresh_token":"claude-refresh-2","expires_in":28800}"#
        let servers = Servers([
            .anthropicUsage: [.init(401, #"{"error":{"type":"authentication_error"}}"#), .init(200, Answers.claude)],
            .anthropicToken: [.init(200, rotation)],
        ])
        let desk = try await Polls.desk(servers)
        await desk.poll(Polls.claude, .scheduled)

        #expect(servers.sent(to: .anthropicUsage).map { $0.value(forHTTPHeaderField: "Authorization") }
            == ["Bearer claude-access-1", "Bearer claude-access-2"])
        #expect(servers.sent(to: .anthropicToken).count == 1)
        // The usage GET, the refresh and the second GET, two seconds each; the reading is the second answer's.
        let kept = try #require(try await desk.answered().only)
        #expect(kept.asking == Asking(account: Self.claude, at: Polls.moment, trigger: .scheduled, took: .seconds(6),
                                      outcome: .reading(Self.claudeReading(at: Polls.moment + 6))))
        #expect(kept.answer == Data(Answers.claude.utf8))
    }

    @Test("A rate limit is no reading, and no request leaves until the time the answer gave has passed")
    func aRateLimit() async throws {
        let servers = Servers([.openAIUsage: [.init(429, headers: ["Retry-After": "600"], #"{"detail":"slow down"}"#)]])
        let desk = try await Polls.desk(servers)
        await desk.poll(Polls.codex, .manual)
        #expect(desk.last(Polls.codex) == .noReading(.rateLimited))

        // The answer came two seconds in, and asked for ten minutes from then.
        servers.clock.advance(by: .seconds(599))
        await desk.poll(Polls.codex, .manual)
        await desk.poll(Polls.codex, .networkRestored)
        #expect(servers.sent.count == 1)

        servers.clock.advance(by: .seconds(1))
        await desk.poll(Polls.codex, .manual)
        #expect(servers.sent.count == 2)

        let kept = try await desk.answered()
        #expect(kept.map(\.asking.outcome) == [.noReading(.rateLimited), .noReading(.rateLimited)])
        #expect(kept.first?.answer == Data(#"{"detail":"slow down"}"#.utf8))
    }

    @Test("An answer the parser cannot read is an unreadable answer, kept byte for byte")
    func anUnreadableAnswer() async throws {
        let unreadable = #"{"five_hour":null,"limits":[]}"#
        let servers = Servers([.anthropicUsage: [.init(200, unreadable)]])
        let desk = try await Polls.desk(servers)
        await desk.poll(Polls.claude, .wake)

        let kept = try #require(try await desk.answered().only)
        #expect(kept.asking == Asking(account: Self.claude, at: Polls.moment, trigger: .wake, took: .seconds(2),
                                      outcome: .noReading(.unreadableAnswer)))
        #expect(kept.answer == Data(unreadable.utf8))
        #expect(desk.last(Polls.claude) == .noReading(.unreadableAnswer))
    }
}
