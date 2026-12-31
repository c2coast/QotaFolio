import Foundation
import Kit
import Testing

/// How many requests a person's sessions make while agents run. Each case says launches by the session's requests when an
/// agent began and when it ended, and asks what a layout's agents are likely to bring.
@Suite("What sessions do while agents run")
struct SessionHabitsTests {
    /// One agent of a launch: the session's requests at its start and at its end, and when it began.
    struct Out { let start: Int, end: Int, at: Double, minutes: Double }

    static func world(_ launches: [Out], kind: Run.Kind = .subagent, background: Bool? = nil) -> EstimateWorld {
        var world = EstimateWorld()
        world.turns(5)
        for (place, out) in launches.enumerated() {
            world.runs.append(EstimateWorld.run("w\(place)", "w\(place)", kind, .launch, parent: "c", "claude-opus-5-6", "high", type: nil, at: out.at, minutes: out.minutes,
                                                requests: 20, context: (20_000, 77_000), tokens: EstimateWorld.units(1), outcome: .answer,
                                                session: (out.start, out.end), background: background))
        }
        return world
    }

    /// The requests that so many agents bring.
    static func requests(_ world: EstimateWorld, _ agents: Int) throws -> Double {
        guard case .handling(let habits) = try world.estimate(EstimateWorld.layout(EstimateWorld.builders(agents))).sized(.handling).basis else {
            Issue.record("the session's part has no figure")
            return 0
        }
        return habits.requests
    }

    /// Two agents go out at once, at request 3. One reports after request 5 and the other after 9, and one request more reads
    /// that: from 3 to 9 are 6, and with that one 7 for two agents. So 3.5 for each of up to four.
    @Test func `reports that arrive alone`() throws {
        let waves = (0..<5).flatMap { (wave: Int) -> [Out] in [Out(start: 3 + 20 * wave, end: 5 + 20 * wave, at: Double(wave * 100 - 9000), minutes: 10),
                                              Out(start: 3 + 20 * wave, end: 9 + 20 * wave, at: Double(wave * 100 - 9000), minutes: 30)] }
        let world = Self.world(waves)
        #expect(try Self.requests(world, 1) == 3.5)
        #expect(try Self.requests(world, 4) == 14)
        #expect(try Self.requests(world, 40) == 14)
        // Four waves are too few, and four requests for each are assumed.
        #expect(try Self.requests(Self.world(Array(waves.prefix(8))), 2) == 8)
    }

    /// The session made no request from each launch to its end, because it waited: the reports came back as one.
    @Test func `reports that arrive together`() throws {
        let waves = (0..<5).flatMap { (wave: Int) -> [Out] in (0..<3).map { _ in Out(start: 3 + wave, end: 3 + wave, at: Double(wave * 100 - 9000), minutes: 10) } }
        #expect(try Self.requests(Self.world(waves), 7) == 1)
        // The same rows of agents in the background arrived alone, and the session was idle: one request for three agents.
        #expect(abs(try Self.requests(Self.world(waves, background: true), 3) - 1) < 1e-9)
    }

    /// The five waves of a workflow say nothing of how a session handles its agents, alone or together.
    @Test func `a workflow counts for neither`() throws {
        let waves = (0..<5).map { Out(start: 3 + $0, end: 3 + $0, at: Double($0 * 100 - 9000), minutes: 10) }
        #expect(try Self.requests(Self.world(waves, kind: .workflow), 2) == 8)
    }

    /// Two copies of the plugin heard the same session on two days, and each counted from 0. Their agents overlap in the
    /// counts and not in time, so they are launches apart: of 5 and of 3 requests for one agent, six of one and five of the
    /// other. Taken as one launch each pair would be 5 requests for two agents.
    @Test func `two copies of the plugin that count from 0 again`() throws {
        let first = (0..<6).map { Out(start: 10 * $0, end: 10 * $0 + 4, at: Double($0 * 100 - 9000), minutes: 10) }
        let second = (0..<5).map { Out(start: 10 * $0, end: 10 * $0 + 2, at: Double($0 * 100 - 5000), minutes: 10) }
        #expect(try Self.requests(Self.world(first + second), 1) == 5)
    }

    @Test func `with fewer than five turns of sessions the session's part is not known`() throws {
        var world = EstimateWorld.worked()
        world.runs.removeAll { $0.kind == .main }
        world.turns(4)
        let said = try world.said(EstimateWorld.layout(EstimateWorld.builders()))
        #expect(said.contains("2. This session's own turns, from the launch to the last report: not known. Fewer than five turns of your sessions are on record."))
    }
}
