import Foundation

/// A value of a layout's JSON, or of the request around one, as it was written. `JSONSerialization` would hand a `true` over as a number.
///
/// A value past 32 levels refuses the whole. The reader calls itself once for each level, and it runs on the hub's own queue, whose stack is small: some 300 levels, in a body of
/// under a kilobyte, ended the whole app. The deepest number of a request, in the first of two layouts, lies nine deep.
enum JSON: Decodable, Sendable {
    case object([String: JSON]), array([JSON]), text(String), number(Double), truth(Bool), null

    init(from decoder: any Decoder) throws {
        guard decoder.codingPath.count < Self.deepest else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "a value lies more than \(Self.deepest) deep"))
        }
        let one = try decoder.singleValueContainer()
        self = if one.decodeNil() {
            .null
        } else if let truth = try? one.decode(Bool.self) {
            .truth(truth)
        } else if let number = try? one.decode(Double.self) {
            .number(number)
        } else if let text = try? one.decode(String.self) {
            .text(text)
        } else if let array = try? one.decode([JSON].self) {
            .array(array)
        } else {
            .object(try one.decode([String: JSON].self))
        }
    }

    private static let deepest = 32
}

/// The fields of one object of a layout, each read in one way, with the refusal that names the object and the field.
struct Fields {
    typealias Refusal = Takeoff.Refusal

    /// What a refusal calls the object: `The layout`, or `Line "builders"`.
    let at: String
    let values: [String: JSON]

    init(at: String, _ values: [String: JSON]) { (self.at, self.values) = (at, values) }

    func refusal(_ key: String, _ what: String, _ form: String) -> Refusal { Refusal("\(at): \(key) \(what). \(form)") }

    /// Refuses a field that is none of these.
    func know(_ names: [String], in part: String? = nil) throws(Refusal) {
        guard let unknown = values.keys.sorted().first(where: { !names.contains($0) }) else { return }
        throw Refusal("\(at)\(part.map { ": \($0)" } ?? "") has a field \"\(Takeoff.printed(unknown, most: 40))\", which nothing reads."
            + " Its fields are \(names.dropLast().joined(separator: ", ")) and \(names.last!).")
    }

    func inside(_ key: String, _ value: JSON) throws(Refusal) -> Fields {
        guard case .object(let object) = value else { throw refusal(key, "is not an object", "It holds the fields of the line's work.") }
        return Fields(at: at, object)
    }

    func text(_ key: String, _ form: String = "It is a text.") throws(Refusal) -> String? {
        guard let value = values[key] else { return nil }
        guard case .text(let text) = value, !text.allSatisfy(\.isWhitespace) else { throw refusal(key, "is not a text with something in it", form) }
        return text
    }

    func required(_ key: String, _ form: String) throws(Refusal) -> String {
        guard let text = try text(key, form) else { throw refusal(key, "is missing", form) }
        return text
    }

    func word<Word: CaseIterable & RawRepresentable>(_ key: String, _: Word.Type) throws(Refusal) -> Word? where Word.RawValue == String {
        let form = "It is one of \(Word.allCases.map(\.rawValue).joined(separator: ", "))."
        guard let text = try text(key, form) else { return nil }
        guard let word = Word(rawValue: text) else { throw refusal(key, "is \"\(Takeoff.printed(text, most: 40))\"", form) }
        return word
    }

    func truth(_ key: String) throws(Refusal) -> Bool? {
        guard let value = values[key] else { return nil }
        guard case .truth(let truth) = value else { throw refusal(key, "is neither true nor false", "It is one of the two, in no quotation marks.") }
        return truth
    }

    func list(_ key: String, _ form: String) throws(Refusal) -> [JSON] {
        guard let value = values[key] else { return [] }
        guard case .array(let list) = value else { throw refusal(key, "is not a list", form) }
        return list
    }

    func texts(_ key: String) throws(Refusal) -> [String] {
        let form = "It is a list of texts."
        var texts: [String] = []
        for value in try list(key, form) {
            guard case .text(let text) = value, !text.allSatisfy(\.isWhitespace) else { throw refusal(key, "holds something that is not a text", form) }
            texts.append(text)
        }
        return texts
    }

    func paths(_ key: String) throws(Refusal) -> [String] {
        var paths: [String] = []
        for value in try list(key, Self.pathForm) { paths.append(try Self.path(value, key, self)) }
        return paths
    }

    private static let pathForm = #"It is a list of whole paths, such as ["/work/shared.md"]."#

    static func path(_ value: JSON, _ key: String, _ fields: Fields) throws(Refusal) -> String {
        guard case .text(let path) = value else { throw fields.refusal(key, "holds a path that is not a text", pathForm) }
        guard path.hasPrefix("/") else {
            throw fields.refusal(key, "holds \"\(Takeoff.printed(path))\", which is not a whole path", "A path starts at the root, such as /work/shared.md.")
        }
        return path
    }

    // MARK: - Numbers

    func whole(_ key: String, most: Int, _ form: String) throws(Refusal) -> Int? {
        guard let value = values[key] else { return nil }
        guard let number = Self.whole(value, most: most) else { throw refusal(key, "is not such a number", form) }
        return number
    }

    static func whole(_ value: JSON, most: Int) -> Int? {
        guard case .number(let number) = value, number == number.rounded(), 0...Double(most) ~= number else { return nil }
        return Int(number)
    }

    /// A count with where it came from. Each way to be wrong has its own words, because it is the field everyone writes.
    func quantity(_ key: String) throws(Refusal) -> Takeoff.Quantity {
        let form = #"is a number with where it came from, such as {"counted": 7}"#
        guard let value = values[key] else { throw refusal(key, "is missing", "It \(form).") }
        guard case .object(let object) = value else { throw Refusal("\(at): \(key) \(form).") }
        let sources = ["counted", "stated", "assumed", "between"]
        try Fields(at: at, object).know(sources + ["why"], in: key)
        let named = sources.filter { object[$0] != nil }
        guard let source = named.first, named.count == 1 else {
            throw refusal(key, named.isEmpty ? "says no number" : "says \(named.joined(separator: " and "))", "It has one of counted, stated, assumed and between.")
        }
        func number(_ value: JSON) throws(Refusal) -> Int {
            guard let number = Self.whole(value, most: FanOut.most) else {
                throw refusal(key, "holds something that is not a whole number from 0 to \(FanOut.most)", "It \(form).")
            }
            return number
        }
        func why(_ example: String) throws(Refusal) -> String {
            let form = "Say it in a few words, such as \(example)."
            guard let why = try Fields(at: "\(at): \(key)", object).text("why", form) else { throw refusal(key, "is \(source) with no why", form) }
            return why
        }
        switch source {
        case "counted": return .counted(try number(object[source]!))
        case "stated": return .stated(try number(object[source]!))
        case "assumed": return .assumed(try number(object[source]!), why: try why(#"{"assumed": 7, "why": "one for each module"}"#))
        default:
            let form = #"{"between": [3, 14], "why": "how many findings there are"}"#
            guard case .array(let ends) = object[source]!, ends.count == 2 else {
                throw refusal(key, "is between something that is not two numbers", "It is the lowest and the highest, such as \(form).")
            }
            let (low, high) = (try number(ends[0]), try number(ends[1]))
            guard low <= high else { throw refusal(key, "runs from \(low) to \(high)", "The lower number comes first, such as \(form).") }
            return .between(low, high, why: try why(form))
        }
    }

    /// What one agent takes against a usual one.
    func size(_ key: String) throws(Refusal) -> Takeoff.Size? {
        guard let value = values[key] else { return nil }
        let form = #"It is what one takes against a usual agent, in tenths from 0.1 to 10, with why, such as {"assumed": 1.4, "why": "each has five scenes"}."#
        guard case .object(let object) = value else { throw refusal(key, "is not an object", form) }
        if let source = ["counted", "stated", "between"].first(where: { object[$0] != nil }) {
            throw refusal(key, "is \(source), and it is always assumed, because it is a judgement and no count of things", form)
        }
        try Fields(at: at, object).know(["assumed", "why"], in: key)
        guard case .number(let times)? = object["assumed"] else { throw refusal(key, "says no number", form) }
        guard 0.1...10 ~= times else { throw refusal(key, "is outside 0.1 to 10", form) }
        guard abs(times * 10 - (times * 10).rounded()) < 1e-6 else { throw refusal(key, "is finer than a tenth", form) }
        guard let why = try Fields(at: "\(at): \(key)", object).text("why", form) else { throw refusal(key, "is assumed with no why", form) }
        return Takeoff.Size(times: times, why: why)
    }
}
