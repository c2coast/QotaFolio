import Foundation

/// How a parser reads one value of a provider's answer, as `JSONSerialization` hands it: the same way
/// for every provider, so no two parsers read a number or a word apart.
public enum Wire {
    /// A finite number, sent as a number or as the text of one. A JSON true or false is no number.
    public static func number(_ value: Any?) -> Double? {
        let number: Double? = switch value {
        case let n as NSNumber where CFGetTypeID(n) != CFBooleanGetTypeID(): n.doubleValue
        case let s as String: Double(s.trimmingCharacters(in: .whitespaces))
        default: nil
        }
        return number.flatMap { $0.isFinite ? $0 : nil }
    }

    /// A string with something in it, trimmed.
    public static func text(_ value: Any?) -> String? {
        guard let s = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    /// A kind word as a person reads it, the label of a limit whose row names nothing else:
    /// `weekly_omelette` is "Weekly omelette".
    public static func readable(_ word: String) -> String? {
        let words = word.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " })
        guard let first = words.first else { return nil }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + words.dropFirst().map(String.init)).joined(separator: " ")
    }
}
