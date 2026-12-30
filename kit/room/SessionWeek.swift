import Foundation

/// When the week of the plan a session runs on resets, as the session's last post said. Here a session is a
/// Claude Code session, and not the short limit of a provider that a reading can hold. The session's
/// limits come from Claude Code, which reads them from the headers of an answer, so a session that has had no
/// answer yet has none to say.
public nonisolated enum SessionWeek: Equatable, Sendable {
    /// The session has said no limits: the post carries none, or an empty list.
    case unknown
    /// The session has said limits, and none is the all-models week. (Named `noWeek`: `.none` reads as an optional's.)
    case noWeek
    /// The all-models week resets at this minute.
    case resets(ResetTime)

    /// What a session's limits say of its week: Claude Code's kind `seven_day` is the all-models week.
    public init(_ limits: [LimitSaid]?) {
        guard let limits, !limits.isEmpty else { self = .unknown; return }
        self = limits.first { $0.kind == "seven_day" }.map { .resets(ResetTime($0.resetsAt)) } ?? .noWeek
    }

    /// An ISO time as Claude Code writes it, `2026-12-13T10:00:00.000Z`, or without the fraction, from 1970 to
    /// the year 2100. Nil for anything else.
    public static func time(_ iso: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        guard let date = formatter.date(from: iso) ?? plain.date(from: iso),
              date.timeIntervalSince1970 >= 0, date.timeIntervalSince1970 <= 4_102_444_800 else { return nil }
        return date
    }

    /// The word the work log and `QOTA_SESSION_WEEK` read it by: `unknown`, `none`, or the ISO time of the minute.
    public var word: String {
        switch self {
        case .unknown: return "unknown"
        case .noWeek: return "none"
        case .resets(let time):
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.string(from: time.instant)
        }
    }

    /// The week a `QOTA_SESSION_WEEK` value names, or nil for a value that is not a time.
    public init?(environment value: String?) {
        guard let value, let date = Self.time(value) else { return nil }
        self = .resets(ResetTime(date))
    }
}

/// The signed-in accounts of Claude that a session's work falls on, by its week.
public nonisolated enum SessionAccounts {
    /// Every account when the week is unknown; none when it is none; otherwise each whose all-models week,
    /// in its newest reading, resets at the same minute. An account of another provider, and one whose
    /// sign-in is lost, is never among them. `newest` holds each account's newest reading.
    public static func falling(on week: SessionWeek, among accounts: [Account], newest: [Reading]) -> [Account] {
        let claude = accounts.filter { $0.provider == .anthropic && $0.status == .connected }
        switch week {
        case .unknown:
            return claude
        case .noWeek:
            return []
        case .resets(let time):
            return claude.filter { account in
                newest.first { $0.account == account.id }?.limit(.week)?.resets == time
            }
        }
    }

    /// The session's account: the one that matches, when the week is a reset time and exactly one account has it.
    /// An unknown week names no account, though one is signed in: nobody knows whose session it is.
    public static func account(on week: SessionWeek, among accounts: [Account], newest: [Reading]) -> Account? {
        guard case .resets = week else { return nil }
        let falling = falling(on: week, among: accounts, newest: newest)
        return falling.count == 1 ? falling[0] : nil
    }
}
