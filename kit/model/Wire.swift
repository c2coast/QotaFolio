import Foundation

/// How a parser reads one value of a provider's answer, as `JSONSerialization` hands it: the same way
/// for every provider, so no two parsers read a number, a word or a time apart. Of a sign-in's answers, the
/// device code's and the profile are read the same way, through the app's `WireValue`.
public enum Wire {
    /// A number below 2^53, sent as a number or as the text of one. A JSON true or false is no number. A
    /// larger one counts nothing an account has, a `Double` no longer holds it exactly, and past 2^63 it
    /// would stop the app where it is made whole, so it is read as not sent.
    public static func number(_ value: Any?) -> Double? {
        let number: Double? = switch value {
        case let n as NSNumber where CFGetTypeID(n) != CFBooleanGetTypeID(): n.doubleValue
        case let s as String: Double(s.trimmingCharacters(in: .whitespaces))
        default: nil
        }
        return number.flatMap { $0.magnitude < 9_007_199_254_740_992 ? $0 : nil }
    }

    /// A string with something in it, trimmed.
    public static func text(_ value: Any?) -> String? {
        guard let s = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    /// A time in ISO 8601, with fractional seconds, as `2026-08-27T13:07:23.215745+00:00`, or without, as
    /// `2033-05-18T03:33:20Z`. Neither formatter reads the other's spelling, so both are tried.
    public static func date(_ value: Any?) -> Date? {
        guard let text = text(value) else { return nil }
        let fractional = ISO8601DateFormatter(), plain = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        plain.formatOptions = [.withInternetDateTime]
        return fractional.date(from: text) ?? plain.date(from: text)
    }

    /// A kind word as a person reads it, the label of a limit whose row names nothing else:
    /// `weekly_omelette` is "Weekly omelette".
    public static func readable(_ word: String) -> String? {
        let words = word.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " })
        guard let first = words.first else { return nil }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + words.dropFirst().map(String.init)).joined(separator: " ")
    }
}
