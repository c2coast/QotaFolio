import Foundation
import Kit

/// The made-up account of the tests that work a case by hand, in UTC. It was read Wed 3 Dec 2025 at
/// 12:00: the week at 47 used, so 53 left, resetting Fri 5 Dec 13:00. It was asked again at 12:05. The
/// moment is 12:10. At the week's pace, 47 points in 119 of its 168 hours land at 66.4, so the week
/// lasts with about 34 left.
enum HandAccount {
    static let read = date(3, 12, 0), asked = date(3, 12, 5), moment = date(3, 12, 10)

    /// Its name is "Work" and its provider ChatGPT, signed in unless a test says otherwise.
    static let signedIn = Account.made("Work", .openai)
    static let signedOut = Account.made("Work", .openai, .needsSignIn(failedRevision: nil))

    static func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: 2025, month: 12, day: day, hour: hour, minute: minute))!
    }

    static func words(at moment: Date = moment, twelveHour: Bool = false) -> TimeWords {
        TimeWords(timeZone: TimeZone(identifier: "UTC")!, twelveHour: twelveHour, now: moment)
    }

    static func week(_ used: Double, resets: Date? = date(5, 13, 0)) -> SentReading.Limit {
        SentReading.Limit(kind: .week, used: used, resets: resets)
    }

    static func session(_ used: Double, resets: Date? = date(3, 14, 0)) -> SentReading.Limit {
        SentReading.Limit(kind: Limit.Kind(model: nil, period: .session), used: used, resets: resets)
    }

    static func reading(at: Date = read, _ limits: [SentReading.Limit] = [week(47)], plan: String? = nil,
                        extraUsage: SentReading.ExtraUsage? = nil, credits: SentReading.Credits? = nil) -> SentReading {
        SentReading(account: signedIn.id, at: at, limits: limits, plan: plan, extraUsage: extraUsage, credits: credits)
    }

    static func failed(_ reason: NoReading, at: Date = asked) -> Asking {
        Asking(account: signedIn.id, at: at, trigger: .scheduled, took: .seconds(1), outcome: .noReading(reason))
    }

    /// The account now, from its readings and its newest asking.
    static func now(_ account: Account = signedIn, _ readings: [SentReading] = [reading()], asked: Asking? = nil, at moment: Date = moment) -> AccountNow {
        AccountNow(account, readings: readings, asked: asked, words: words(at: moment))
    }
}

extension Account {
    static func made(_ name: String, _ provider: Provider, _ status: Status = .connected) -> Account {
        Account(id: AccountID(name), provider: provider, name: name, order: 0, status: status, identity: nil)
    }
}
