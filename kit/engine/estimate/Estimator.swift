import Foundation

extension Estimate {
    /// Prices a layout from the record. One layout on one record is priced the same every time.
    ///
    /// - `files`: what the caller measured at `takeoff.paths`.
    /// - `session`: the calling session, or nil when it is not known.
    /// - `runs` and `record`: of the thirty days before `now`.
    /// - `ran`: for a line, the ids of its agents that have ended.
    public init(
        of takeoff: Takeoff, files: NamedFiles, session: CallingSession?, runs: [Run], record: WorkRecord, ran: [LineID: [String]] = [:], at now: Date
    ) {
        let estimator = Estimator(files, session, runs, record, ran, agents: takeoff.agentsOfBodies, at: now)
        var all = takeoff.withAddedLines(asksLater: (estimator.laterRate ?? 0) > 0)
        let sized = estimator.sized(all)
        // Nothing is asked later of agents that nothing sizes.
        all.lines.removeAll { line in !sized.contains { $0.line == line.id } }
        (at, self.takeoff, lines) = (now, all, sized)
        learned = estimator.learned
        held = learned.rangeStandsOn.map { estimator.pastMisses.held($0.size, at: now) } ?? 0
        misses = Draws.misses(learned)
        notCounted = NotCounted(
            unmeasured: estimator.unmeasured(all), unnamed: files.files(under: all.source, besides: all.lines.flatMap(\.paths)),
            nested: all.lines.contains { $0.agents?.to != nil } || all.lines.allSatisfy { $0.agents == nil } ? nil : estimator.past.nestedShare)
    }
}

/// What prices the lines: the record read once, and the arithmetic of `price/` on what it says.
private struct Estimator {
    typealias Family = FanOut.Family

    let files: NamedFiles, session: CallingSession?
    let past: PastAgents, habits: SessionHabits, prices: ModelPrices, ladder: Ladder
    let ran: [LineID: [String]]
    /// Whether past agents, and panes, wrote more to the hour's cache than to the five minutes'.
    let agentsWriteHour: Bool, panesWriteHour: Bool
    let laterRate: Double?
    let pastMisses: PastMisses, learned: Learned

    /// `agents`: how many the layout has that a past body of work would count.
    init(
        _ files: NamedFiles, _ session: CallingSession?, _ runs: [Run], _ record: WorkRecord, _ ran: [LineID: [String]], agents: Double, at now: Date
    ) {
        (self.files, self.session, self.ran) = (files, session, ran)
        let used = runs.map { ($0.endedAt, $0.model) } + record.runs.map { ($0.endedAt, $0.model) }
        prices = ModelPrices(used.sorted { $0.0 < $1.0 }.map(\.1))
        past = PastAgents(runs, record.runs, prices: prices, at: now)
        habits = SessionHabits(runs, past)
        ladder = Ladder(past)
        pastMisses = PastMisses(PastBody.bodies(of: past), ladder)
        learned = pastMisses.learned(for: agents, at: now)
        func writeHour(_ work: [PastWork]) -> Bool {
            work.reduce(0) { $1.shape!.turns.reduce($0) { $0 + $1.tokens.written1h - $1.tokens.written5m } } > 0
        }
        agentsWriteHour = writeHour(past.launches.filter { $0.shape != nil })
        panesWriteHour = writeHour(past.panes)
        laterRate = past.laterRate
    }

    // MARK: - The lines

    /// How a line's work follows from how many agents each line holds.
    private enum Work {
        /// One agent, by how many there are: the briefs of a line are shared out among its agents.
        case each(Family, (Double) -> Double)
        case fixed(Family, Double)
        case handling(Family, Handling)
        case later(Double)
    }

    func sized(_ takeoff: Takeoff) -> [Estimate.Sized] {
        let counts = takeoff.lines.map { $0.agents?.count }
        let middle = counts.map { $0?.middle ?? 0 }
        var bases: [Estimate.Basis] = [], work: [Work?] = []
        for line in takeoff.lines {
            let (basis, one): (Estimate.Basis, Work?) = switch line.work {
            case .agents(let agents): size(line.id, agents)
            case .session(let own): size(own)
            case .added where line.id == .handling: handling(takeoff, middle)
            case .added: laterRate.map { (.later(rate: $0), .later($0)) }!
            }
            bases.append(basis)
            work.append(one)
        }
        // The lines whose agents are asked again later.
        let asked = takeoff.lines.indices.filter { takeoff.lines[$0].agents?.kind == .subagent }

        func units(_ place: Int, _ counts: [Double]) -> [Family: Double]? {
            switch work[place] {
            case .each(let family, let one)?: return [family: counts[place] * one(counts[place])]
            case .fixed(let family, let units)?: return [family: units]
            case .handling(let family, let handling)?: return [family: handling.units(counts)]
            case .later(let rate)?:
                var sum: [Family: Double] = [:]
                for place in asked {
                    if case .each(let family, let one)? = work[place] { sum[family, default: 0] += rate * counts[place] * one(counts[place]) }
                }
                return sum.isEmpty ? nil : sum
            case nil: return nil
            }
        }

        let (low, high) = (counts.map { Double($0?.lowest ?? 0) }, counts.map { Double($0?.highest ?? 0) })
        let open = counts.indices.filter { low[$0] < high[$0] }
        let drawn = open.map { Draws.counts(from: Int(low[$0]), to: Int(high[$0]), of: takeoff.lines[$0].id) }
        var draws: [[Double]] = open.isEmpty ? [] : Array(repeating: middle, count: Draws.count)
        for (place, counts) in zip(open, drawn) {
            for draw in counts.indices { draws[draw][place] = counts[draw] }
        }

        return takeoff.lines.indices.compactMap { place in
            let line = takeoff.lines[place], likely = units(place, middle)
            if line.id == .later, likely == nil { return nil }
            var spread: Estimate.Spread?
            if likely != nil {
                let (low, high) = (units(place, low)!, units(place, high)!)
                var drawn: [Family: [Double]] = [:]
                if low != high {
                    for family in low.keys { drawn[family] = draws.map { units(place, $0)![family]! } }
                }
                spread = Estimate.Spread(low: low, high: high, drawn: drawn)
            }
            let one: [Family: Double]? = if case .each(let family, let one)? = work[place] { [family: one(middle[place])] } else { nil }
            return Estimate.Sized(line: line.id, basis: bases[place], one: one, likely: likely, spread: spread)
        }
    }

    /// What one agent of a line is multiplied by, with all that it is given, before any agent of the line has ended. `isLevelled`:
    /// whether past bodies of work say anything of such a line.
    private func correction(isLevelled: Bool, size: Takeoff.Size?) -> Double {
        (isLevelled ? learned.level : 1) * (size == nil ? 1 : Learned.sizeCorrection)
    }

    private func size(_ id: LineID, _ agents: Takeoff.Agents) -> (Estimate.Basis, Work?) {
        guard let family = agents.model ?? session?.family, let effort = agents.effort ?? session?.effort else { return (.none(.noSession), nil) }
        let price = prices.price(of: family), isPane = agents.kind == .pane
        let briefs = Double(agents.briefs.count), highest = Double(agents.count.highest)
        func times(_ count: Double) -> Double { agents.size?.times ?? (count > 0 ? max(1, briefs / count) : 1) }
        let carried = files.tokens(of: agents.carries).tokens, read = files.tokens(of: agents.reads)
        let correction = correction(isLevelled: agents.isLikePastBodies, size: agents.size)
        func given(_ usual: UsualAgent, _ count: Double) -> OneAgent {
            OneAgent(usual, times: times(count), carried: carried, read: read.tokens, at: price, isHour: isPane ? panesWriteHour : agentsWriteHour) * correction
        }
        let shortest = Double(agents.minutes ?? 0) / 2
        let of: Ladder.Asked.Work = agents.again != nil ? .message : isPane ? .pane : .launch
        let asked = Ladder.Asked(family: family, effort: effort, type: agents.type, of: of, shortest: shortest, ran: ran[id] ?? [])
        guard let one = ladder.one(asked) else {
            return (.none(.tooFew(family, of: of == .message ? .messages : isPane ? .panes : .agents, shortest: shortest)), nil)
        }
        return (.agents(Estimate.OnAgents(family: family, effort: effort, ran: one.ran, usual: one.usual, given: one.usual.map { given($0, highest) },
                                          times: times(agents.count.middle),
                                          isFromBriefs: agents.size == nil && highest > 0 && briefs > Double(max(1, agents.count.lowest)),
                                          isReadingMeasured: read.isAnyMeasured)),
                .each(family) { count in one.units { given($0, count).whole } })
    }

    private func size(_ own: Takeoff.OwnWork) -> (Estimate.Basis, Work?) {
        guard let size = own.size else { return (.none(.noSize), nil) }
        guard let session else { return (.none(.noSession), nil) }
        let price = prices.price(of: session), requestPrice = prices.requestPrice(of: session), context = Double(session.context)
        guard let (usual, isEveryModel) = ladder.job(for: session, at: price) else { return (.none(.tooFewAgents), nil) }
        let read = files.tokens(of: own.reads)
        let correction = correction(isLevelled: true, size: size)
        let given = OneAgent(usual, times: size.times, inContext: context, read: read.tokens, at: price,
                             requestsAt: requestPrice, isHour: agentsWriteHour) * correction
        return (.session(Estimate.OnJob(usual: usual, isEveryModel: isEveryModel, session: session, size: size,
                                        context: OneAgent.context(usual, context, at: requestPrice) * correction, given: given,
                                        isReadingMeasured: read.isAnyMeasured)), .fixed(session.family, given.whole))
    }

    /// The first added line. The agents that report to the session go out in the launches that `after` makes. A line that
    /// sends work back is a launch of its own. One script starts all its agents, so workflow lines that wait on each other are
    /// one launch, which goes out when the first of them does.
    private func handling(_ takeoff: Takeoff, _ counts: [Double]) -> (Estimate.Basis, Work?) {
        guard let session else { return (.none(.noSession), nil) }
        guard let request = habits.request else { return (.none(.tooFewTurns), nil) }
        var launches: [(key: [LineID?], launch: Handling.Launch)] = []
        for (place, line) in takeoff.lines.enumerated() {
            guard let agents = line.agents, agents.to == nil else { continue }
            let isWorkflow = agents.kind == .workflow
            var after = agents.after
            while isWorkflow, let before = after.flatMap({ takeoff[$0]?.agents }), before.kind == .workflow { after = before.after }
            let key = [after, agents.again == nil ? nil : line.id]
            let at = launches.firstIndex { $0.key == key && $0.launch.isWorkflow == isWorkflow } ?? launches.endIndex
            if at == launches.endIndex { launches.append((key, Handling.Launch(isWorkflow: isWorkflow))) }
            launches[at].launch.lines.append((
                place, habits.brief ?? 0, agents.returns.map { Double($0) / 4 } ?? (isWorkflow ? 0 : habits.report ?? 0),
                isAlone: agents.arrive.map { $0 == .alone } ?? !habits.isTogether))
        }
        let handling = Handling(launches.map(\.launch), context: Double(session.context), habits: habits, request: request, at: prices.requestPrice(of: session))
        let agents = takeoff.lines.compactMap(\.agents).filter { $0.to == nil && $0.kind != .workflow }
        return (.handling(Estimate.OnHabits(
            handling: handling, family: session.family, requests: handling.requests(counts), launched: counts,
            saysBriefs: habits.brief != nil || agents.isEmpty,
            saysReports: habits.report != nil || agents.allSatisfy { $0.returns != nil })), .handling(session.family, handling))
    }

    // MARK: - What no figure holds

    /// The paths of any use that are not there, and then the files that lines carry and read and nothing can measure.
    func unmeasured(_ takeoff: Takeoff) -> [(path: String, why: NamedFiles.Unmeasured)] {
        let counted = takeoff.lines.flatMap { line in
            switch line.work {
            case .agents(let agents): agents.carries + agents.reads
            case .session(let own): own.reads
            case .added: [String]()
            }
        }
        let missing = takeoff.paths.filter { files.isMissing($0) && !counted.contains($0) }
        return missing.map { ($0, .missing) } + files.tokens(of: counted).unmeasured
    }
}

private extension Takeoff {
    /// How many agents a past body of work would count, which chooses the bodies that set the range. An agent that another
    /// agent launches is in no body, so a line whose `to` names agents is left out. A pane leads bodies, so one that names
    /// panes counts.
    var agentsOfBodies: Double {
        lines.compactMap(\.agents).filter { agents in
            agents.isLikePastBodies && agents.to.flatMap { self[$0]?.agents }.map { $0.kind == .pane } ?? true
        }.reduce(0) { $0 + $1.count.middle }
    }
}

extension Takeoff.Agents {
    /// Whether what past bodies took says anything of such agents, so that the level multiplies them: they are no panes and no
    /// messages. Whether a body would count them too is another question, which `agentsOfBodies` answers: agents that agents
    /// launch are levelled as a session's are, and not counted.
    var isLikePastBodies: Bool { again == nil && kind != .pane }
}

private extension OneAgent {
    init(work: Double, carries: Double?, reads: Double?) { (self.work, self.carries, self.reads) = (work, carries, reads) }

    /// So many times all of it.
    static func * (one: OneAgent, times: Double) -> OneAgent {
        OneAgent(work: one.work * times, carries: one.carries.map { $0 * times }, reads: one.reads.map { $0 * times })
    }
}
