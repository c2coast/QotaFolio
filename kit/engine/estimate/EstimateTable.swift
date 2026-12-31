/// A table of an answer: each column as wide as its widest cell, four spaces between two, and two before the first.
enum EstimateTable {
    static func said(_ rows: [[String]]) -> [String] {
        let columns = rows.map(\.count).max() ?? 0
        let widths = (0..<columns).map { column in rows.map { $0.count > column ? $0[column].count : 0 }.max()! }
        return rows.map { row in
            let last = row.lastIndex { !$0.isEmpty } ?? 0
            return "  " + row[...last].enumerated().map { place, cell in place == last ? cell : cell + String(repeating: " ", count: widths[place] + 4 - cell.count) }.joined()
        }
    }
}
