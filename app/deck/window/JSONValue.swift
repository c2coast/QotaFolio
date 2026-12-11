import Foundation

/// A JSON value of any shape, held as it was read. The memory keeps what a later build wrote and this build does not
/// know, and writes it back unchanged.
public nonisolated enum JSONValue: Equatable, Sendable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: any Decoder) throws {
        let single = try decoder.singleValueContainer()
        if single.decodeNil() { self = .null }
        else if let v = try? single.decode(Bool.self) { self = .bool(v) }
        else if let v = try? single.decode(Double.self) { self = .number(v) }
        else if let v = try? single.decode(String.self) { self = .string(v) }
        else if let v = try? single.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try single.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: any Encoder) throws {
        var single = encoder.singleValueContainer()
        switch self {
        case .null: try single.encodeNil()
        case let .bool(v): try single.encode(v)
        case let .number(v): try single.encode(v)
        case let .string(v): try single.encode(v)
        case let .array(v): try single.encode(v)
        case let .object(v): try single.encode(v)
        }
    }
}
