import Foundation
import Kit

/// Version 1.0.0's catalog and its two books of history without one of their accounts, each as 1.0.0 would have written it
/// for the accounts that remain.
///
/// The account's entry is cut out of the file's bytes, and every other byte stays as it is. A file that is decoded and
/// encoded again would not come out the same: `JSONSerialization` writes a snapshot's 43.1 as 43.100000000000001, and
/// `LegacyHistory` decodes only the fields that it needs. 1.0.0 wrote each file with no space in it and its keys sorted, so
/// what is left once an entry and one comma are gone is what 1.0.0's encoder gives for the shorter list.
///
/// Pure functions of the file's bytes, which `Recorder.forget(_:in:)` reads and writes.
nonisolated enum LegacyRemoval {
    /// The catalog without the account, with the places that remain numbered from 0 in the order they had, as 1.0.0's
    /// `remove` left them. The rows stay in the file's order, which in a file that 1.0.0 wrote is the order of the places
    /// too. An emptied catalog is `{"accounts":[],"schemaVersion":1}`. Nil when the catalog does not name the account.
    static func catalog(_ data: Data, without account: AccountID) throws -> Data? {
        try cut(data, without: account, \.id) { rows in
            let places = try rows.map { row in
                guard let value = try members(of: row).first(where: { $0.key == "displayOrder" })?.value,
                      let place = try? JSONDecoder().decode(Int.self, from: Data(row[value])) else { throw unreadable }
                return (value: value, place: place)
            }
            let ranked = places.indices.sorted { (places[$0].place, $0) < (places[$1].place, $1) }
            return rows.indices.map { index in
                let rank = ranked.firstIndex(of: index)!, value = places[index].value
                return rows[index][..<value.lowerBound] + Array("\(rank)".utf8) + rows[index][value.upperBound...]
            }
        }
    }

    /// A book of history without the account's entry, as 1.0.0's `forget` left it. Nil when the book does not name the
    /// account.
    static func book(_ data: Data, without account: AccountID) throws -> Data? {
        try cut(data, without: account, \.account) { $0 }
    }

    /// The ids of a file's accounts, in its order: `id` in the catalog, `account` in a book.
    private struct Names: Decodable {
        let accounts: [Entry]

        struct Entry: Decodable { let id: Wrapped?, account: Wrapped? }
        struct Wrapped: Decodable { let rawValue: UUID }
    }

    private static let unreadable = LegacyHistory.Unreadable(description: "it names the account and is not a file as version 1.0.0 wrote it")

    /// A file that does not hold the id's text needs no reading, so one that cannot be read and does not name the account is
    /// nobody's concern. One that does and cannot be read throws, because its account cannot be cut out of it. `kept` gets
    /// the entries that remain and says how each is written.
    private static func cut(_ data: Data, without account: AccountID, _ name: KeyPath<Names.Entry, Names.Wrapped?>,
                            _ kept: ([ArraySlice<UInt8>]) throws -> [ArraySlice<UInt8>]) throws -> Data? {
        guard data.range(of: Data(account.rawValue.utf8)) != nil else { return nil }
        // The decoder says that the bytes are JSON, which `members(of:)` takes for granted.
        guard let names = try? JSONDecoder().decode(Names.self, from: data).accounts.map({ $0[keyPath: name]?.rawValue.uuidString }) else {
            throw unreadable
        }
        guard names.contains(account.rawValue) else { return nil }
        let bytes = Array(data)
        guard let list = try members(of: bytes[...]).first(where: { $0.key == "accounts" })?.value else { throw unreadable }
        let entries = try members(of: bytes[list])
        guard entries.count == names.count, let first = entries.first, let last = entries.last else { throw unreadable }
        let remaining = try kept(zip(entries, names).filter { $0.1 != account.rawValue }.map { bytes[$0.0.value] })
        var changed = Data(bytes[..<first.value.lowerBound])
        changed.append(contentsOf: remaining.joined(separator: [UInt8(ascii: ",")]))
        changed.append(contentsOf: bytes[last.value.upperBound...])
        return changed
    }

    /// The values directly inside one object or array of valid JSON, each with its key when it has one, and where its bytes
    /// are. A comma, a colon or a bracket counts only outside a text, and only at the depth of the object's own members.
    private static func members(of json: ArraySlice<UInt8>) throws -> [(key: String?, value: Range<Int>)] {
        var members: [(key: String?, value: Range<Int>)] = []
        var (depth, isText, isEscaped, key, start) = (0, false, false, String?.none, json.startIndex)
        for index in json.indices {
            let byte = json[index]
            if isText {
                if isEscaped { isEscaped = false } else if byte == UInt8(ascii: "\\") { isEscaped = true } else if byte == UInt8(ascii: "\"") { isText = false }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""):
                isText = true
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                depth += 1
                if depth == 1 { start = index + 1 }
            case UInt8(ascii: ":") where depth == 1:
                key = try JSONDecoder().decode(String.self, from: Data(json[start..<index]))
                start = index + 1
            case UInt8(ascii: ",") where depth == 1:
                members.append((key, start..<index))
                (key, start) = (nil, index + 1)
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                depth -= 1
                guard depth == 0 else { continue }
                let isEmpty = json[start..<index].allSatisfy { $0 == 0x20 || (0x09...0x0D).contains($0) }
                if !isEmpty { members.append((key, start..<index)) }
                return members
            default:
                break
            }
        }
        throw unreadable
    }
}
