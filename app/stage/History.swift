#if DEBUG
import Foundation
import Kit

nonisolated extension RecordingForm {
    /// An account's readings before the moment, as a few points of each limit. The app polled every
    /// `every` minutes, from the first point of any limit to the last, and between two points a limit
    /// read on the straight line between them.
    nonisolated struct History: Decodable {
        let every: Int
        let plan: String?
        /// Each limit by its name: `week`, `session`, or a model's, such as `Fable week`.
        let limits: [String: Limit]

        struct Limit: Decodable {
            /// Each `[time, percent used]`, in time order. Two points at one time are a step, and the
            /// limit reads the second from that time on.
            let used: [Point]
            /// When the limit resets. A poll reads the first reset after it, and none after the last.
            let resets: [String]?
        }

        struct Point: Decodable {
            let at: String
            let used: Double

            init(from decoder: any Decoder) throws {
                var pair = try decoder.unkeyedContainer()
                at = try pair.decode(String.self)
                used = try pair.decode(Double.self)
            }
        }

        func readings(of account: AccountID, _ times: RecordingTimes, at place: String) throws -> [SentReading] {
            guard every > 0 else { throw Recording.Unreadable(description: "\(times.file.path): \(place).every: a poll comes at least every minute") }
            let limits = try self.limits.map { name, limit in
                let at = "\(place).limits.\(name)"
                let points = try limit.used.map { (at: try times.date($0.at, at: "\(at).used"), used: $0.used) }
                guard !points.isEmpty, zip(points, points.dropFirst()).allSatisfy({ $0.at <= $1.at }) else {
                    throw Recording.Unreadable(description: "\(times.file.path): \(at).used: the points come in time order, at least one")
                }
                let resets = try (limit.resets ?? []).map { try times.date($0, at: "\(at).resets") }.sorted()
                return (kind: try Self.kind(name, file: times.file, at: at), points: points, resets: resets)
            }.sorted { Self.rank($0.kind) < Self.rank($1.kind) }
            guard let start = limits.map({ $0.points[0].at }).min(), let end = limits.map({ $0.points[$0.points.count - 1].at }).max() else {
                return []
            }
            return stride(from: start.timeIntervalSince1970, through: end.timeIntervalSince1970, by: Double(every * 60)).compactMap { seconds in
                let t = Date(timeIntervalSince1970: seconds)
                let read = limits.compactMap { limit in
                    Self.used(at: t, limit.points).map { SentReading.Limit(kind: limit.kind, used: $0, resets: limit.resets.first { $0 > t }) }
                }
                return read.isEmpty ? nil : SentReading(account: account, at: t, limits: read, plan: plan)
            }
        }

        /// The limit's reading at `t` on the line through its points, or none outside them.
        static func used(at t: Date, _ points: [(at: Date, used: Double)]) -> Double? {
            guard let first = points.first, let last = points.last, first.at <= t, t <= last.at,
                  let i = points.lastIndex(where: { $0.at <= t }) else { return nil }
            guard i + 1 < points.count else { return points[i].used }
            let (a, b) = (points[i], points[i + 1])
            return a.used + (b.used - a.used) * t.timeIntervalSince(a.at) / b.at.timeIntervalSince(a.at)
        }

        static func kind(_ name: String, file: URL, at place: String) throws -> Kit.Limit.Kind {
            switch name {
            case "week": return .week
            case "session": return Kit.Limit.Kind(model: nil, period: .session)
            default:
                if name.hasSuffix(" week") { return .modelWeek(String(name.dropLast(5))) }
                if name.hasSuffix(" session") { return Kit.Limit.Kind(model: String(name.dropLast(8)), period: .session) }
                throw Recording.Unreadable(description: "\(file.path): \(place): a limit is week, session, or a model's, such as Fable week")
            }
        }

        /// The week, then a model's week, then the rest.
        private static func rank(_ kind: Kit.Limit.Kind) -> Int {
            kind == .week ? 0 : kind.period == .week ? 1 : 2
        }
    }
}
#endif
