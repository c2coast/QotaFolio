import Foundation

/// The one reader of a layout's JSON. It refuses the whole layout at the first thing it cannot read as written, in a
/// sentence that names the line and the field and one that gives the form, and it guesses nothing. A field it does not
/// know is refused too: Claude Code checks no tool's input, and a misspelled `returns` would be lost without a word. `EstimateAsk` reads the request
/// around a layout in the same way.
extension Takeoff {
    /// Why a layout is not read, and what the field looks like.
    public struct Refusal: Error, Equatable, CustomStringConvertible {
        public let description: String
        init(_ description: String) { self.description = description }
    }

    public init(json: Data) throws(Refusal) {
        guard let value = try? JSONDecoder().decode(JSON.self, from: json) else {
            throw Refusal("The layout is not JSON. \(Self.form)")
        }
        try self.init(value)
    }

    /// One that a request holds.
    init(_ value: JSON) throws(Refusal) {
        guard case .object(let object) = value else { throw Refusal("The layout is not an object. \(Self.form)") }
        let fields = Fields(at: "The layout", object)
        try fields.know(["name", "source", "leftOut", "lines"])
        let name = try fields.required("name", "It says in a few words what the work is.")
        guard case .array(let listed)? = object["lines"], (1...100).contains(listed.count) else {
            throw Refusal("The layout: lines is not a list of 1 to 100 lines. \(Self.form)")
        }
        var lines: [Line] = []
        for (place, line) in listed.enumerated() { lines.append(try Self.line(line, place: place + 1)) }
        self.init(name: name, source: try fields.paths("source"), leftOut: try fields.texts("leftOut"), lines: lines, isHeadCount: false)
        try refuseBrokenLinks()
    }

    private static let form = #"It is one object, such as {"name": "seven stories", "lines": [{"id": "builders", "does": "builds one story", "#
        + #""agents": {"model": "opus", "effort": "high", "count": {"counted": 7}}}]}."#

    // MARK: - A line

    private static func line(_ value: JSON, place: Int) throws(Refusal) -> Line {
        guard case .object(let object) = value else { throw Refusal(#"Line \#(place) is not an object. It has an id, does, and one of agents or session."#) }
        let id = try Fields(at: "Line \(place)", object).required("id", "It is a short name that no other line has.")
        let fields = Fields(at: "Line \"\(printed(id, most: 40))\"", object)
        try fields.know(["id", "does", "quote", "agents", "session"])
        guard id != "session" else { throw Refusal(#"\#(fields.at): the id "session" stands for the calling session. Give the line another name."#) }
        let does = try fields.required("does", "It says in a few words what the line does, such as \"builds one story from its ticket\".")
        let work: Work
        switch (object["agents"], object["session"]) {
        case (let agents?, nil): work = .agents(try Self.agents(try fields.inside("agents", agents)))
        case (nil, let session?): work = .session(try own(try fields.inside("session", session)))
        case (nil, nil):
            throw Refusal("\(fields.at) has neither agents nor session. It has one of the two: agents for work that agents do, session for work that the session does itself.")
        case (_?, _?):
            throw Refusal("\(fields.at) has both agents and session. It has one of the two, and what the other does is a line of its own.")
        }
        return Line(id: .layout(id), does: does, quote: try fields.text("quote"), work: work)
    }

    private static func agents(_ fields: Fields) throws(Refusal) -> Agents {
        try fields.know(["model", "effort", "count", "again", "after", "type", "kind", "size", "briefs", "carries", "reads", "returns", "to", "arrive"])
        func named<Word: CaseIterable & RawRepresentable>(_ key: String, _: Word.Type) throws(Refusal) -> Word? where Word.RawValue == String {
            let words = Word.allCases.map(\.rawValue) + ["session"]
            let form = "It is one of \(words.joined(separator: ", "))."
            let word = try fields.required(key, form)
            guard words.contains(word) else { throw fields.refusal(key, "is \"\(printed(word, most: 40))\"", form) }
            return Word(rawValue: word)
        }
        var briefs: [Brief] = []
        for brief in try fields.list("briefs", #"It is a list, such as [{"path": "/work/ticket.md"}]."#) { briefs.append(try Self.brief(brief, "briefs", fields)) }
        var agents = Agents(model: try named("model", FanOut.Family.self), effort: try named("effort", FanOut.Effort.self), count: try fields.quantity("count"))
        agents.type = try fields.text("type")
        agents.kind = try fields.word("kind", Kind.self) ?? .subagent
        agents.briefs = briefs
        (agents.carries, agents.reads) = (try fields.paths("carries"), try fields.paths("reads"))
        agents.returns = try fields.whole("returns", most: 1_000_000, "It is the characters of the report that each gives back, a whole number from 0 to 1000000.")
        agents.to = try fields.text("to").flatMap { $0 == "session" ? nil : .layout($0) }
        agents.arrive = try fields.word("arrive", Arrival.self)
        agents.size = try fields.size("size")
        agents.again = try fields.text("again").map(LineID.layout)
        agents.after = try fields.text("after").map(LineID.layout)
        return agents
    }

    private static func own(_ fields: Fields) throws(Refusal) -> OwnWork {
        try fields.know(["size", "brief", "reads"])
        return OwnWork(size: try fields.size("size"), brief: try fields.values["brief"].map { value throws(Refusal) in try brief(value, "brief", fields) },
                       reads: try fields.paths("reads"))
    }

    private static func brief(_ value: JSON, _ key: String, _ fields: Fields) throws(Refusal) -> Brief {
        let form = #"A brief is a file, {"path": "/work/ticket.md"}, or its words, {"text": "Draw story 01."}."#
        guard case .object(let object) = value else { throw fields.refusal(key, "holds a brief that is not an object", form) }
        let brief = Fields(at: fields.at, object)
        if let unknown = object.keys.sorted().first(where: { !["path", "text"].contains($0) }) {
            throw fields.refusal(key, "holds a brief with the field \"\(printed(unknown, most: 40))\"", form)
        }
        switch (object["path"], object["text"]) {
        case (_?, _?): throw fields.refusal(key, "holds a brief with both path and text", form)
        case (nil, nil): throw fields.refusal(key, "holds a brief with neither path nor text", form)
        case (let path?, nil): return .path(try Fields.path(path, key, fields))
        case (nil, _?): return .text(try brief.required("text", form))
        }
    }

    // MARK: - Between lines

    /// Every line that another names is there, and nothing waits on itself.
    private func refuseBrokenLinks() throws(Refusal) {
        var ids: Set<LineID> = []
        for line in lines where !ids.insert(line.id).inserted {
            throw Refusal("Two lines have the id \"\(line.id.said)\". Each line has an id that no other has.")
        }
        for line in lines {
            guard let agents = line.agents else { continue }
            func refusal(_ key: String, _ id: LineID, _ what: String, _ form: String) -> Refusal {
                Refusal("Line \"\(line.id.said)\": \(key) names \"\(id.said)\", and \(what). \(form)")
            }
            if let to = agents.to, self[to]?.agents == nil {
                throw refusal("to", to, "no line of agents has that id", "It is \"session\" or the id of a line of agents.")
            }
            if let again = agents.again {
                let form = "It is the id of the line whose agents are written to again."
                guard let first = self[again]?.agents else { throw refusal("again", again, "no line of agents has that id", form) }
                guard first.again == nil else { throw refusal("again", again, "that line is an again line itself", form) }
            }
            if let after = agents.after, self[after] == nil {
                throw refusal("after", after, "no line has that id", "It is the id of the line that has to end first.")
            }
            for (key, next) in [("to", \Agents.to), ("after", \Agents.after)] {
                var passed: Set<LineID> = [line.id], at = agents[keyPath: next]
                while let id = at {
                    guard passed.insert(id).inserted else {
                        throw refusal(key, agents[keyPath: next]!, "following \(key) from line to line comes back to a line it has passed",
                                      key == "to" ? "Agents report to whoever launched them, and in the end to the session." : "A line cannot wait on itself.")
                    }
                    at = self[id]?.agents?[keyPath: next]
                }
            }
        }
    }
}
