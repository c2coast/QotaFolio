import Foundation

// How a post's words and numbers are read, by the rules at the head of `Said.swift`.

/// A word of the protocol that reads as `unknown` when this reader does not know it.
public protocol LenientWord: RawRepresentable, Decodable where RawValue == String {
    static var unknown: Self { get }
}

extension LenientWord {
    public init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }
}

extension KeyedDecodingContainer {
    /// A time in milliseconds since 1970, or a length of time: from 0 to 1 January 2100. A fraction is dropped.
    func time(_ key: Key) throws -> Int64 {
        let n = try decode(Double.self, forKey: key)
        guard n >= 0, n <= 4_102_444_800_000 else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "\(n) is not a time from 1970 to the year 2100 in milliseconds.")
        }
        return Int64(n)
    }

    func timeIfPresent(_ key: Key) throws -> Int64? {
        try contains(key) && !decodeNil(forKey: key) ? time(key) : nil
    }

    /// A sum of dollars: a finite number from 0 to a million, or nil for anything else, which refuses nothing.
    func dollarsIfSaid(_ key: Key) -> Double? {
        guard let n = (try? decodeIfPresent(Double.self, forKey: key)) ?? nil, n.isFinite, n >= 0, n <= 1_000_000 else { return nil }
        return n
    }

    /// A count of tokens or of tools: from 0 to a thousand million.
    func countIfPresent(_ key: Key) throws -> Int? {
        try contains(key) && !decodeNil(forKey: key) ? count(key) : nil
    }

    /// A count that has to be there. The tokens of a whole turn go past a thousand million, so `most` says another bound.
    func count(_ key: Key, most: Int = 1_000_000_000) throws -> Int {
        let n = try decode(Int.self, forKey: key)
        guard n >= 0, n <= most else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "\(n) is not a count from 0 to \(most).")
        }
        return n
    }

    /// An id or a name that the record keeps: from 1 to 200 UTF-16 units.
    func id(_ key: Key) throws -> String {
        let text = try decode(String.self, forKey: key)
        guard 1...200 ~= text.utf16.count else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "it is \(text.utf16.count) long, and not from 1 to 200.")
        }
        return text
    }

    func idIfPresent(_ key: Key) throws -> String? {
        try contains(key) && !decodeNil(forKey: key) ? id(key) : nil
    }
}
