import Foundation

extension AccountNow.MenuBar {
    /// The menu bar's part for an account of this standing. `newest` is its newest reading, when that
    /// holds a limit.
    ///
    /// Only an account whose numbers are current, or may be again by themselves, has a battery to fill.
    /// One that needs a sign-in is no longer asked, and its old level would look like a live one.
    init(_ standing: AccountNow.Standing, newest: Reading?, in words: TimeWords) {
        switch (standing, newest) {
        case (.needsSignIn, _):
            self.init(outline: "needs sign-in")
        case (.waiting, _):
            self.init(outline: "waiting for its first reading")
        case (.failed(let failed), nil):
            self.init(outline: "no reading at \(words.day(failed.at)). \(failed.reason.why)")
        case (.noLimit, _), (.read, nil):
            self.init(outline: "its newest reading holds no limit")
        case (.read, let newest?):
            self.init(newest.limits, in: words)
        case (.failed(let failed), let newest?):
            let level = Self(newest.limits, in: words)
            let since = ", as of \(words.day(newest.at)). \(failed.sentence.dropLast())"
            self.init(fill: level.fill, text: level.text + since, spoken: level.spoken + since)
        }
    }

    /// The outline alone, and why, which reads and sounds the same.
    private init(outline why: String) {
        self.init(fill: nil, text: why, spoken: why)
    }

    /// The week, or the first limit of an account with no week, and a session beside it while one
    /// is open. A labelled limit is not among them, and an account with no other has the outline
    /// alone.
    private init(_ limits: [Limit], in words: TimeWords) {
        let now = words.now
        let known = AccountNow.order(limits).filter { if case .labelled = $0.kind.scope { false } else { true } }
        guard let limit = known.first else {
            self.init(outline: "its limits are on its card")
            return
        }
        let what = limit.kind.subject, span = limit.kind.period.span
        if let resets = limit.resets, now >= resets.instant {
            let reset = "\(what) reset \(words.day(resets.instant))"
            self.init(fill: .init(limit: limit.kind, left: 100, level: Level(used: 0)), text: reset, spoken: "\(reset), not read since")
            return
        }
        if limit.used.value >= 100 {
            // A used-up account is back when the card says it is, by the limit it waits for. Only one
            // model's limit can be spent here with the account not used up, and it is back at its own reset.
            let (last, back) = AccountNow.UsedUp(limits, at: now).map { ($0.limit, $0.back) } ?? (limit.kind, limit.resets)
            let spent = "\(last.subject) spent" + (back.map { ", back \(words.day($0.instant))" } ?? "")
            self.init(fill: .init(limit: limit.kind, left: 0, level: Level(used: limit.used.value)), text: spent, spoken: spent)
            return
        }
        let left = Whole.left(limit.used.value)
        let session = known.dropFirst().first { other in
            other.kind == .session && other.resets.map { now < $0.instant } ?? true
        }.map { Whole.left($0.used.value) }
        self.init(fill: .init(limit: limit.kind, left: left, level: Level(used: limit.used.value)),
                  text: "\(left)% left \(span)" + (session.map { ", \($0)% this session" } ?? ""),
                  spoken: "\(left) percent left \(span)" + (session.map { ", \($0) percent this session" } ?? ""))
    }
}

private extension Limit.Kind {
    /// How the menu bar names the limit it shows: "week", "session", or the row's title.
    var subject: String {
        switch (name, period) {
        case (nil, .week): "week"
        case (nil, .session): "session"
        default: title
        }
    }
}

private extension Limit.Period {
    var span: String {
        switch self {
        case .week: "this week"
        case .session: "this session"
        case .other: "until it resets"
        }
    }
}
