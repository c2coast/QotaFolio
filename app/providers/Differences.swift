import Foundation
import Kit

/// One thing a reading says otherwise than the reading it was held against: the field, and what each
/// says of it. The fixture test says all three. `tools/capture` says only the field, because the readings
/// it holds against each other are a person's own.
struct Difference: Hashable, Sendable {
    /// Such as `limit "week"`, `limit "model Fable, week" reset` or `plan`.
    let field: String
    let expected: String
    let got: String
}

extension SentReading {
    /// What this reading says otherwise than the one expected of the same answer: the account, the
    /// moment, then the limits, matched by their kind, the first of a kind with the first. Their order is
    /// held only when nothing before it differs. Then the plan, the extra usage and the credits. Empty
    /// when the two are the same reading.
    func differences(from expected: SentReading) -> [Difference] {
        var found: [Difference] = []
        func differ<T: Equatable>(_ field: String, _ want: T, _ have: T, _ say: (T) -> String) {
            if want != have { found.append(Difference(field: field, expected: say(want), got: say(have))) }
        }
        differ("account", expected.account.rawValue, account.rawValue) { $0 }
        differ("moment", expected.at, at, Self.time)

        let want = Self.occurrences(expected.limits), have = Self.occurrences(limits)
        let haveBy = Dictionary(uniqueKeysWithValues: have), wantBy = Dictionary(uniqueKeysWithValues: want)
        for (key, limit) in want {
            let field = "limit \"\(Self.name(key.kind))\""
            guard let got = haveBy[key] else {
                found.append(Difference(field: field, expected: Self.percent(limit.used), got: "absent"))
                continue
            }
            differ(field, limit.used, got.used, Self.percent)
            differ(field + " reset", limit.resets, got.resets) { $0.map(Self.time) ?? "absent" }
            differ(field + " severity", limit.severity, got.severity) { $0?.rawValue ?? "none" }
        }
        for (key, limit) in have where wantBy[key] == nil {
            found.append(Difference(field: "limit \"\(Self.name(key.kind))\"", expected: "absent", got: Self.percent(limit.used)))
        }
        if found.isEmpty { differ("the limits' order", want.map(\.0), have.map(\.0)) { $0.map { Self.name($0.kind) }.joined(separator: "; ") } }

        differ("plan", expected.plan, plan) { $0.map { "\"\($0)\"" } ?? "absent" }
        switch (expected.extraUsage, extraUsage) {
        case let (want?, have?):
            differ("extra usage enabled", want.isEnabled, have.isEnabled) { $0 ? "yes" : "no" }
            differ("extra usage monthly limit", want.monthlyLimit, have.monthlyLimit) { $0.map(Self.number) ?? "absent" }
            differ("extra usage used", want.usedCredits, have.usedCredits, Self.number)
            differ("extra usage utilization", want.utilization, have.utilization) { $0.map(Self.number) ?? "absent" }
            differ("extra usage currency", want.currency, have.currency) { $0 ?? "absent" }
        case (nil, nil): break
        default: differ("extra usage", expected.extraUsage == nil, extraUsage == nil) { $0 ? "absent" : "present" }
        }
        switch (expected.credits, credits) {
        case let (want?, have?):
            differ("credits", want.count, have.count) { String($0) }
            differ("credits in dollars", want.dollars, have.dollars) { $0.map(Self.number) ?? "absent" }
        case (nil, nil): break
        default: differ("credits", expected.credits == nil, credits == nil) { $0 ? "absent" : "present" }
        }
        return found
    }

    /// A limit and which of its kind it is, from 0, so two limits of one kind are two.
    struct Occurrence: Hashable {
        let kind: Kit.Limit.Kind
        let n: Int
    }

    static func occurrences(_ limits: [Limit]) -> [(Occurrence, Limit)] {
        var seen: [Kit.Limit.Kind: Int] = [:]
        return limits.map { limit in
            defer { seen[limit.kind, default: 0] += 1 }
            return (Occurrence(kind: limit.kind, n: seen[limit.kind, default: 0]), limit)
        }
    }

    /// A kind as the fixtures write it: "week", "session", "2592000 seconds", "model Fable, week",
    /// "label Weekly omelette, week".
    static func name(_ kind: Kit.Limit.Kind) -> String {
        let period = switch kind.period {
        case .week: "week"
        case .session: "session"
        case .other(let seconds): "\(number(seconds)) seconds"
        }
        return switch kind.scope {
        case .everyModel: period
        case .model(let model): "model \(model), \(period)"
        case .labelled(let label): "label \(label), \(period)"
        }
    }

    static func percent(_ used: Double) -> String { "\(number(used)) percent" }

    static func number(_ x: Double) -> String {
        x == x.rounded() && abs(x) < 1e15 ? String(Int64(x)) : String(x)
    }

    static func time(_ date: Date) -> String {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format.string(from: date)
    }
}
