import Foundation
import Kit
import Testing

/// What an estimate says of work that a session does itself, on `EstimateWorld`'s record: an agent makes 20 requests, and one of the session's is 0.066 units.
@Suite("A session's own work, in words")
struct EstimateOwnWorkTests {
    /// The first case of the page's two ways, 6.336 units: 1.3 percent.
    @Test func `the session's own work, and the same with no word on its size`() throws {
        let itself = { (size: String) in #"{"id": "stories", "does": "draws six stories", "session": {\#(size)}}"# }
        let said = try EstimateWorld.worked().said(EstimateWorld.layout(itself(#""size": {"assumed": 6, "why": "six stories, each like a builder's"}"#)))
        #expect(said.contains("1. stories, this session, draws six stories: 1.3%."))
        #expect(said.contains("The layout takes it as 6 of your usual Opus agent at high: six stories, each like a builder's."
            + " Such an agent makes about 20 requests, and this session is taken to make as many for the same work, each re-reading its context, which is 200 thousand tokens now."))
        #expect(said.contains { $0.hasSuffix("For work that a session does itself, a range like this is not tested.") })
        #expect(try EstimateWorld.worked().said(EstimateWorld.layout(EstimateWorld.builders(), itself("")))
            .contains("3. stories, this session, draws six stories: not known: the layout does not say how large it is."))
    }

    /// Six times 20 requests at a price of one would be 1.6 percent beside the 1.3 that is said, and show the 0.8 that is allowed for a size.
    @Test func `beside the session's own work the price of a request is not said`() throws {
        let itself = #"{"id": "stories", "does": "draws six stories", "session": {"size": {"assumed": 6, "why": "six stories"}}}"#
        let said = try EstimateWorld.worked().said(EstimateWorld.layout(EstimateWorld.builders(), itself))
        #expect(said.contains { $0.hasPrefix("When agents report one at a time,") && $0.hasSuffix(" Each re-reads the context, which is 200 thousand tokens now.") })
    }

    /// Ten agents at high make 20 requests. One at max made 42: (42 + 10 × 20) / 11 = 22. Of the older table none says its requests.
    @Test func `the requests of a session's own work name the effort that they lean on`() throws {
        var world = EstimateWorld.worked()
        world.session = CallingSession(model: "claude-opus-5-6", effort: .max, context: 200_000)
        let layout = try EstimateWorld.layout(EstimateTests.itself(1)), taken = "This session is taken to make as many for the same work,"
        #expect(world.said(layout).contains { $0.contains(" You have run none at max, so its requests are those of your 10 at high: about 20 requests. \(taken)") })
        world.agents(1, "claude-opus-5-6", "max", requests: 42)
        #expect(world.said(layout).contains { $0.contains(" You have run 1 at max, so its requests lean on those of your 10 at high: about 22 requests. \(taken)") })
        world.rows.append(AgentRun(agent: "old", model: "claude-opus-5-6", effort: "max", startedAt: EstimateWorld.time(-500), endedAt: EstimateWorld.time(-490), dollars: 1))
        #expect(world.said(layout).contains { $0.contains(" Of your 2 at max, 1 has its requests on record, so its requests lean on those of your 10 at high: about 22 requests. \(taken)") })
    }

    /// Fifty Fable agents are on record, in the older table, so what is missing is their requests and not the agents.
    @Test func `the requests of every model's agents say that those of the session's own are missing`() throws {
        var world = EstimateWorld()
        world.agents(10)
        world.turns(5)
        for place in 0..<50 {
            world.rows.append(AgentRun(agent: "f\(place)", model: "claude-fable-5-2", effort: "high", startedAt: EstimateWorld.time(-500), endedAt: EstimateWorld.time(-490), dollars: 1))
        }
        world.account("Personal", model: "claude-fable-5-2")
        world.session = CallingSession(model: "claude-fable-5-2", effort: .high, context: 200_000)
        let itself = #"{"id": "stories", "does": "draws a story", "session": {"size": {"assumed": 1, "why": "one story"}}}"#
        #expect(try world.text(EstimateWorld.layout(itself)).contains(
            "Fewer than five Fable agents of yours have their requests on record, so its requests are those of agents of every model. Such an agent makes about 20 requests, and this session is taken"))
    }
}
