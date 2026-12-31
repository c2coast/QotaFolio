import Foundation

/// How the record keeps an estimate and what its work took: as two texts of JSON, `said` and `took`, each with the version of its form.
///
///     {"v": 1, "level": 0.93, "low": 0.3, "high": 3.2, "asked": {"requests": 14, "units": {"opus": 0.82}},
///      "lines": [
///       {"who": "agents", "family": "opus", "effort": "high", "type": "general-purpose", "kind": "subagent", "lowest": 7, "highest": 7, "isKnown": true,
///        "size": 1, "countedAs": 0.8, "usual": 1, "beside": 0, "one": {"opus": 0.8}, "likely": {"opus": 5.6}},
///       {"who": "ownTurns", "likely": {"opus": 1.3}, "requests": 16}]}
///
///     {"v": 1, "endedAt": 1798999200, "lines": [
///       {"place": 0, "ran": 7, "took": {"opus": 7}, "each": [0.8, 0.9, 1.1, 1, 1.2, 0.9, 1.1]},
///       {"place": 1, "took": {"opus": 1.35}, "requests": 19}],
///      "inNoPart": {"took": {"haiku": 0.05}, "who": [{"family": "haiku", "effort": "low", "type": "Explore", "kind": "subagent", "agents": 1}]},
///      "session": {"requests": 21, "took": {"opus": 1.9}}, "held": {"said": 6.9, "took": 8.4}}
///
/// Work is in the engine's unit by the family of the model that did it, and a time is in seconds since 1970. What is empty, nil or 0 is left out. The two
/// types that are written say what each field is. `KeptEstimate` leaves out its moment, which the record keeps beside it.
///
/// Both are read strictly. A text of another version, with a word that this build does not know or with a place that is no line's is not read at all: a later
/// build wrote it, and that one can.
private let version = 1

extension KeptEstimate {
    public var json: String {
        encoded(Said(level: level, low: ends.lowerBound, high: ends.upperBound, asked: asked.map { Said.Asked(requests: $0.requests, units: $0.units.map(Units.init)) },
                     lines: lines.map(Said.Line.init)))
    }

    /// Nil for one that this build cannot read.
    init?(json: String, at: Date) {
        guard let said = decoded(Said.self, json), said.low <= said.high else { return nil }
        var lines: [Line] = []
        for line in said.lines {
            guard let read = line.read(of: said.lines.count) else { return nil }
            lines.append(read)
        }
        self.init(at: at, level: said.level, ends: said.low...said.high, asked: said.asked.map { Asked(requests: $0.requests, units: $0.units?.work) }, lines: lines)
    }
}

extension EstimateAccount {
    public var json: String {
        encoded(Took(endedAt: endedAt?.timeIntervalSince1970, lines: lines.map(Took.Line.init), alike: alike.isEmpty ? nil : alike, inNoPart: Took.Beside(inNoPart), nested: Took.Beside(nested),
                     older: Took.Beside(older), other: other.map { Took.Other(from: $0.from.timeIntervalSince1970, who: $0.who.map(Took.Who.init)) }, running: running.orNil,
                     session: session.map { Took.Session(requests: $0.requests, took: $0.took.map(Units.init)) }, held: held.map { Took.Held(said: $0.said, took: $0.took) }))
    }

    /// - `kept`: the estimate that it is of. Nil for one that this build cannot read, and for one that is not of this estimate.
    init?(json: String, of kept: KeptEstimate) {
        guard let took = decoded(Took.self, json), took.lines.map(\.place) == Array(kept.lines.indices),
              took.alike?.joined().allSatisfy(kept.lines.indices.contains) ?? true else { return nil }
        endedAt = took.endedAt.map(Date.init(timeIntervalSince1970:))
        lines = took.lines.map(\.read)
        alike = took.alike ?? []
        (inNoPart, nested, older) = (took.inNoPart?.read ?? Beside(), took.nested?.read ?? Beside(), took.older?.read ?? Beside())
        other = took.other.map { Other(from: Date(timeIntervalSince1970: $0.from), who: $0.who.map(\.read)) }
        running = took.running ?? 0
        session = took.session.map { Session(requests: $0.requests, took: $0.took?.work) }
        held = took.held.map { Held(said: $0.said, took: $0.took) }
    }
}

// MARK: - The forms

private struct Version: Decodable { let v: Int }

private func encoded(_ form: some Encodable) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    // Numbers and words always encode. A figure that is no number, which nothing makes today, would be a word that no build reads.
    encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "infinite", negativeInfinity: "-infinite", nan: "none")
    return String(decoding: try! encoder.encode(form), as: UTF8.self)
}

private func decoded<Form: Decodable>(_ form: Form.Type, _ json: String) -> Form? {
    let data = Data(json.utf8), decoder = JSONDecoder()
    guard (try? decoder.decode(Version.self, from: data))?.v == version else { return nil }
    return try? decoder.decode(Form.self, from: data)
}

extension FanOut.Family: Codable {}
extension FanOut.Effort: Codable {}
extension Takeoff.Kind: Codable {}

/// Work by its models, as an object of a name for each.
private struct Units: Codable {
    let work: EstimateAccount.Work

    init(_ work: EstimateAccount.Work) { self.work = work }

    init(from decoder: any Decoder) throws {
        let one = try decoder.singleValueContainer(), named = try one.decode([String: Double].self)
        work = try named.reduce(into: [:]) { work, one in
            guard let family = FanOut.Family(rawValue: one.key) else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "\(one.key) is no model's family")) }
            work[family] = one.value
        }
    }

    func encode(to encoder: any Encoder) throws {
        var one = encoder.singleValueContainer()
        try one.encode(Dictionary(uniqueKeysWithValues: work.map { ($0.key.rawValue, $0.value) }))
    }
}

private struct Said: Codable {
    var v = version
    let level: Double, low: Double, high: Double
    let asked: Asked?
    let lines: [Line]

    struct Asked: Codable { let requests: Int, units: Units? }

    enum Who: String, Codable { case agents, ownWork, ownTurns, askedLater }

    struct Line: Codable {
        let who: Who
        var family: FanOut.Family?, effort: FanOut.Effort?, type: String?, kind: Takeoff.Kind?
        var lowest: Int?, highest: Int?, isKnown: Bool?, to: Int?, again: Int?
        let size: Double?, countedAs: Double?, usual: Double?, beside: Double?, one: Units?, likely: Units?, requests: Double?

        init(_ line: KeptEstimate.Line) {
            who = switch line.who {
            case .agents: .agents
            case .ownWork: .ownWork
            case .ownTurns: .ownTurns
            case .askedLater: .askedLater
            }
            (size, countedAs, usual, beside) = (line.size, line.countedAs, line.usual, line.beside)
            (one, likely, requests) = (line.one.map(Units.init), line.likely.map(Units.init), line.requests)
            guard let agents = line.agents else { return }
            (family, effort, type, kind) = (agents.family, agents.effort, agents.type, agents.kind)
            (lowest, highest, isKnown, to, again) = (agents.lowest, agents.highest, agents.isKnown, agents.to, agents.again)
        }

        /// Nil for a line of agents that does not say how many, and for one that names a place that no line has.
        func read(of count: Int) -> KeptEstimate.Line? {
            let who: KeptEstimate.Who
            switch self.who {
            case .ownWork: who = .ownWork
            case .ownTurns: who = .ownTurns
            case .askedLater: who = .askedLater
            case .agents:
                guard let kind, let lowest, let highest, let isKnown, 0 <= lowest, lowest <= highest, [to, again].allSatisfy({ $0.map { (0..<count).contains($0) } ?? true }) else { return nil }
                who = .agents(KeptEstimate.Agents(family: family, effort: effort, type: type, kind: kind, lowest: lowest, highest: highest, isKnown: isKnown, to: to, again: again))
            }
            return KeptEstimate.Line(who: who, size: size, countedAs: countedAs, usual: usual, beside: beside, one: one?.work, likely: likely?.work, requests: requests)
        }
    }
}

private struct Took: Codable {
    var v = version
    let endedAt: Double?
    let lines: [Line]
    let alike: [[Int]]?
    let inNoPart: Beside?, nested: Beside?, older: Beside?
    let other: Other?
    let running: Int?
    let session: Session?
    let held: Held?

    struct Line: Codable {
        let place: Int, ran: Int?, took: Units?, each: [Double]?
        let stopped: Int?, unheard: Int?, inPart: Int?, messages: Int?, requests: Int?

        init(_ line: EstimateAccount.Line) {
            (place, ran, took, each) = (line.place, line.ran.orNil, line.took.map(Units.init), line.each.isEmpty ? nil : line.each)
            (stopped, unheard, inPart, messages, requests) = (line.stopped.orNil, line.unheard.orNil, line.inPart.orNil, line.messages.orNil, line.requests)
        }

        var read: EstimateAccount.Line {
            EstimateAccount.Line(place: place, ran: ran ?? 0, took: took?.work, each: each ?? [], stopped: stopped ?? 0, unheard: unheard ?? 0, inPart: inPart ?? 0, messages: messages ?? 0, requests: requests)
        }
    }

    struct Beside: Codable {
        let took: Units, messages: Int?, who: [Who]?

        init?(_ beside: EstimateAccount.Beside) {
            guard !beside.isEmpty else { return nil }
            (took, messages, who) = (Units(beside.took), beside.messages.orNil, beside.who.isEmpty ? nil : beside.who.map(Who.init))
        }

        var read: EstimateAccount.Beside { EstimateAccount.Beside(took: took.work, messages: messages ?? 0, who: (who ?? []).map(\.read)) }
    }

    struct Other: Codable { let from: Double, who: [Who] }
    struct Session: Codable { let requests: Int, took: Units? }
    struct Held: Codable { let said: Double, took: Double }

    struct Who: Codable {
        let family: FanOut.Family, effort: FanOut.Effort?, type: String?, kind: Takeoff.Kind, agents: Int

        init(_ who: EstimateAccount.Who) { (family, effort, type, kind, agents) = (who.family, who.effort, who.type, who.kind, who.agents) }

        var read: EstimateAccount.Who { EstimateAccount.Who(family: family, effort: effort, type: type, kind: kind, agents: agents) }
    }
}

private extension Int {
    /// Nil for 0, which is left out.
    var orNil: Int? { self == 0 ? nil : self }
}
