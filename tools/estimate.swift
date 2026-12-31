import Foundation
import Kit
import Store

/// `tools/estimate`: a layout of a body of work, priced by Kit's engine and printed as Claude would read it. The record it is
/// priced from is a made-up one, a JSON file that `tools/estimate-record.swift` reads, or the app's store, opened to read
/// only. With `--hub` the app answers, or `tools/hub`, and keeps the estimate. With `--score` it prints how near the engine comes on a record, and takes no layout. The shell script `tools/estimate` builds this, and its head says each argument.
@main
enum EstimateTool {
    static let usage = """
        usage: tools/estimate <layout.json> --record <record.json | history.sqlite>
                              [--beside <changed.json>] [--session "<model> <effort> <tokens of context>"] [--yardsticks | --perf]
               tools/estimate <layout.json> --record <record.json | history.sqlite> --since <moment> --of <loop> [--account]
                              [--session "<model> <effort> <tokens of context>"]
               tools/estimate <layout.json> --hub <socket> [--beside <changed.json> [--first <number>]] [--yardsticks] [--agent <id>]
               tools/estimate [<layout.json>] --hub <socket> --number <number> [--over yes | no] [--agent <id>]
               tools/estimate --score <record.json | history.sqlite>

        """

    static func main() async throws {
        var arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.first == "--score" {
            guard arguments.count == 2 else { fail(usage, status: 64) }
            print(try await World.score(of: URL(filePath: arguments[1])).text)
            return
        }
        var layout: String?, beside: String?, record: String?, said: String?, isPerf = false, isMeasured = false
        var since: String?, loop: String?, isOver = false
        var hub: String?, asked = HubRequest()
        while !arguments.isEmpty {
            let argument = arguments.removeFirst()
            switch argument {
            case "--record" where !arguments.isEmpty: record = arguments.removeFirst()
            case "--beside" where !arguments.isEmpty: beside = arguments.removeFirst()
            case "--session" where !arguments.isEmpty: said = arguments.removeFirst()
            case "--since" where !arguments.isEmpty: since = arguments.removeFirst()
            case "--of" where !arguments.isEmpty: loop = arguments.removeFirst()
            case "--account": isOver = true
            case "--hub" where !arguments.isEmpty: hub = arguments.removeFirst()
            case "--number" where !arguments.isEmpty: asked.number = number(arguments.removeFirst())
            case "--first" where !arguments.isEmpty: asked.firstNumber = number(arguments.removeFirst())
            case "--over" where ["yes", "no"].contains(arguments.first): asked.isOver = arguments.removeFirst() == "yes"
            case "--agent" where !arguments.isEmpty: asked.agent = arguments.removeFirst()
            case "--perf": isPerf = true
            case "--yardsticks": isMeasured = true
            case _ where !argument.hasPrefix("--") && layout == nil: layout = argument
            default: fail(usage, status: 64)
            }
        }
        if let hub {
            // A number asks for a kept estimate, and else there is a layout to price. The hub knows the record and the session.
            let isAgain = asked.number != nil, isPlain = record == nil && said == nil && since == nil && loop == nil && !isPerf && !isOver
            guard isPlain, isAgain ? beside == nil && asked.firstNumber == nil && !isMeasured : layout != nil && asked.isOver == nil && (beside != nil || asked.firstNumber == nil) else { fail(usage, status: 64) }
            let (first, changed) = (try layout.map(Layout.init), try beside.map(Layout.init))
            (asked.layout, asked.first, asked.isMeasured) = (changed?.json ?? first?.json, changed == nil ? nil : first?.json, isMeasured)
            return try asked.send(to: URL(filePath: hub))
        }
        guard asked.number == nil, asked.firstNumber == nil, asked.isOver == nil, asked.agent == nil else { fail(usage, status: 64) }
        // An estimate is asked for again by its moment and its loop, and not beside another layout.
        guard let layout, let record, (since == nil) == (loop == nil), since != nil ? beside == nil && !isPerf && !isMeasured : !isOver, !(isPerf && isMeasured) else { fail(usage, status: 64) }
        let moment = since.map(moment)
        let first = try Layout(layout), changed = try beside.map(Layout.init)
        let paths = first.takeoff.paths + (changed?.takeoff.paths ?? [])
        var world = record.hasSuffix(".sqlite") ? try await World(store: URL(filePath: record), naming: Set(paths), since: moment)
            : try World(madeUp: URL(filePath: record), isAskedAgain: moment != nil)
        if let said { world.session = session(said) }
        if isPerf {
            try perf(first, changed, world)
        } else if let moment, let loop {
            print(world.answer(first.takeoff, since: moment, of: loop, isOver: isOver))
        } else if isMeasured, let yardsticks = changed.map({ world.yardsticks($0.takeoff, beside: first.takeoff) }) ?? world.yardsticks(first.takeoff, beside: nil) {
            print(yardsticks)
        } else {
            print(changed.map { world.answer(first.takeoff, beside: $0.takeoff) } ?? world.answer(first.takeoff))
        }
    }

    /// A layout with the text it was read from. One that Kit refuses ends the tool with the reason.
    private struct Layout {
        let json: Data, takeoff: Takeoff

        init(_ path: String) throws { try self.init(json: Data(contentsOf: URL(filePath: path))) }

        init(json: Data) throws {
            self.json = json
            do {
                takeoff = try Takeoff(json: json)
            } catch {
                fail("\(error)\n")
            }
        }

        /// The same with twenty lines, its own repeated until there are enough.
        func twenty() throws -> Layout {
            guard var layout = try JSONSerialization.jsonObject(with: json) as? [String: Any], let lines = layout["lines"] as? [[String: Any]] else { fail(usage, status: 64) }
            layout["lines"] = (0..<20).map { place in
                var line = lines[place % lines.count]
                if place >= lines.count { line["id"] = "\(line["id"]!) (\(place / lines.count + 1))" }
                return line
            }
            return try Layout(json: JSONSerialization.data(withJSONObject: layout))
        }
    }

    private static func number(_ said: String) -> Int {
        guard let number = Int(said), number > 0 else { fail("\(said) is not the number of an estimate\n", status: 64) }
        return number
    }

    /// "2026-12-28T14:02:00Z".
    private static func moment(_ said: String) -> Date {
        guard let moment = try? Date(said, strategy: .iso8601) else { fail("--since takes a moment such as 2026-12-28T14:02:00Z\n", status: 64) }
        return moment
    }

    /// "claude-opus-5-6 high 200000".
    private static func session(_ said: String) -> CallingSession {
        let words = said.split(separator: " ").map(String.init)
        guard words.count == 3, let effort = FanOut.Effort(rawValue: words[1]), let context = Int(words[2]),
              let session = CallingSession(model: words[0], effort: effort, context: context) else {
            fail("--session takes a model, an effort and the tokens of context, such as \"claude-opus-5-6 high 200000\"\n", status: 64)
        }
        return session
    }

    // MARK: - The time of an answer

    /// Prices twenty lines against 3,000 runs, fifty times, from the layout's text to the answer's. The runs are the record's own,
    /// repeated until there are enough. Each copy of them is of other sessions, so its bodies of work are bodies of their own.
    /// With a second layout it does the same with the two beside each other, and holds that under twice the time of the one.
    private static func perf(_ first: Layout, _ changed: Layout?, _ world: World) throws {
        let first = try first.twenty(), changed = try changed?.twenty()
        var world = world
        let runs = world.runs
        guard !runs.isEmpty else { fail("--perf repeats the record's runs, and this record holds none\n") }
        world.runs = (0..<3000).map { place in
            var run = runs[place % runs.count]
            let copy = place / runs.count
            (run.turn, run.agent, run.conversation) = ("\(run.turn)-\(copy)", "\(run.agent)-\(copy)", "\(run.conversation)-\(copy)")
            run.parent = run.parent.map { "\($0)-\(copy)" }
            (run.startedAt, run.endedAt) = (run.startedAt.addingTimeInterval(-60 * Double(copy)), run.endedAt.addingTimeInterval(-60 * Double(copy)))
            return run
        }.sorted { ($0.endedAt, $0.turn) < ($1.endedAt, $1.turn) }

        func milliseconds(_ time: Duration) -> String { String(format: "%.1f ms", time / .milliseconds(1)) }
        /// The middle and the 95th percentile of fifty.
        func time(_ what: String, _ answer: () throws -> String) rethrows -> (middle: Duration, high: Duration) {
            let times = try (0..<50).map { _ in try ContinuousClock().measure { _ = try answer() } }.sorted()
            print("\(what) of 20 lines against 3000 runs, 50 times: \(milliseconds(times[24])) at the middle, \(milliseconds(times[47])) at the 95th percentile, \(milliseconds(times[49])) at most.")
            return (times[24], times[47])
        }
        func estimate() throws -> String { world.answer(try Takeoff(json: first.json)) }
        let one = try time("One layout", estimate)
        // The bodies of work that the runs hold, in the answer's own words.
        for line in try estimate().split(separator: "\n") where line.contains("bodies of work") { print("It says: \(line)") }
        var isFast = one.high < .milliseconds(200)
        if let changed {
            let both = try time("Two layouts", { world.answer(try Takeoff(json: first.json), beside: try Takeoff(json: changed.json)) })
            print("Two take \(String(format: "%.2f", both.middle / one.middle)) times what one does, at the middle.")
            isFast = isFast && both.middle < one.middle * 2
        }
        print("estimate: \(isFast ? "pass" : "fail"). The 95th percentile of one is held to 200 ms\(changed == nil ? "" : ", and two to under twice the time of one").")
        exit(isFast ? 0 : 1)
    }

    static func fail(_ message: String, status: Int32 = 1) -> Never {
        FileHandle.standardError.write(Data(message.utf8))
        exit(status)
    }
}
