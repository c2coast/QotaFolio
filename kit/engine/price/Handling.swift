import Foundation

/// What launching agents and reading their reports takes the session, for the whole layout, in the engine's unit of work.
/// Every request re-reads the context, so the size of that context and the number of requests decide it.
struct Handling: Sendable {
    /// Lines whose agents go out at once.
    struct Launch: Sendable {
        /// The lines, by their place in the layout, with the tokens of one brief and of one report.
        var lines: [(place: Int, brief: Double, report: Double, isAlone: Bool)] = []
        /// Whether a script launches them and wakes the session once, at its end.
        let isWorkflow: Bool
    }

    let launches: [Launch]
    let request: SessionRequest
    /// Requests for each agent whose report arrives alone, and whether that is the assumption.
    let requestsEach: Double, isAssumed: Bool

    init(_ launches: [Launch], of request: SessionRequest, habits: SessionHabits) {
        (self.launches, self.request) = (launches, request)
        (requestsEach, isAssumed) = (habits.requests ?? SessionHabits.assumed, habits.requests == nil)
    }

    /// The requests from a launch to its last report, when the lines hold so many agents. No agents bring none, and half an
    /// agent, which is the middle of none and one, half a request.
    func requests(_ launch: Launch, _ counts: [Double]) -> Double {
        func agents(alone: Bool) -> Double { launch.lines.reduce(0) { $1.isAlone == alone ? $0 + counts[$1.place] : $0 } }
        if launch.isWorkflow { return min(1, agents(alone: true) + agents(alone: false)) }
        return min(1, agents(alone: false)) + requestsEach * min(agents(alone: true), SessionHabits.mostAgents)
    }

    func requests(_ counts: [Double]) -> Double { launches.reduce(0) { $0 + requests($1, counts) } }

    func units(_ counts: [Double]) -> Double {
        launches.reduce(0) { sum, launch in
            let requests = requests(launch, counts), agents = launch.lines.reduce(0) { $0 + counts[$1.place] }
            let briefs = launch.isWorkflow ? 0 : launch.lines.reduce(0) { $0 + counts[$1.place] * $1.brief }
            let reports = launch.lines.reduce(0) { $0 + counts[$1.place] * $1.report }
            return sum + min(1, agents) * request.rereading + request.saying(briefs) + requests * request.units + request.taking(in: reports, over: requests)
        }
    }
}
