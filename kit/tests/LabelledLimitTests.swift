import Foundation
import Kit
import Testing

/// A limit of a kind the app does not know, under the provider's own label: a row on the card and
/// nothing else. The week's verdict, the week picture and the menu bar are what they are without it,
/// even when it runs a week and its label is a model's name. Each expected value is worked by hand.
@Suite("A labelled limit")
struct LabelledLimitTests {
    static let design = Limit.Kind(label: "Design", period: .week)
    /// An unknown weekly row whose label is the model's own name, beside the model's week.
    static let fableLabelled = Limit.Kind(label: "Fable", period: .week)

    /// Account A of the frozen record, with both labelled weeks ahead of the limits of every reading of
    /// the week: Design at 40, the labelled Fable at 70, each resetting with the week.
    static let withLabels: [SentReading] = Record.sent[0].map { reading in
        guard let week = reading.limits.first(where: { $0.kind == .week }) else { return reading }
        return SentReading(account: reading.account, at: reading.at, limits: [
            .init(kind: design, used: 40, resets: week.resets),
            .init(kind: fableLabelled, used: 70, resets: week.resets),
        ] + reading.limits)
    }

    /// A fall by its kind, its two polls' times and what it gave back. Its readings carry the labels.
    struct Given: Hashable {
        let kind: Fall.Kind, from: Date, to: Date, givenBack: [Limit.Kind: Double]

        init(_ fall: Fall) {
            (kind, from, to, givenBack) = (fall.kind, fall.before.at, fall.after.at, fall.givenBack)
        }
    }

    /// Everything the graph draws of a week picture.
    struct Drawn: Hashable {
        let model: Limit.Kind?, start: Date, resets: ResetTime, points: [WeekPicture.Point], falls: [Given], gaps: [WeekPicture.Point], gapFalls: [Given?]
        let atLimit: [DateInterval], verdicts: [Limit.Kind: Verdict], forecast: AccountForecast

        init(_ p: WeekPicture) {
            (model, start, resets, points, falls) = (p.model, p.start, p.resets, p.points, p.falls.map(Given.init))
            (gaps, gapFalls) = (p.gaps.flatMap { [$0.before, $0.after] }, p.gaps.map { $0.fall.map(Given.init) })
            (atLimit, verdicts, forecast) = (p.atLimit, p.verdicts, p.forecast)
        }
    }

    @Test("Beside the week and the model's week, the verdicts and falls of every poll are the same")
    func theEngine() {
        let labelled = Forecast(readings: Self.withLabels.map(\.reading))
        #expect(labelled.polls.map(\.verdicts) == Record.a.polls.map(\.verdicts))
        #expect(labelled.polls.map(\.used) == Record.a.polls.map(\.used))
        #expect(labelled.falls.map(Given.init) == Record.a.falls.map(Given.init))
        #expect(labelled.polls.allSatisfy { $0.verdicts.keys.allSatisfy { $0 == .week || $0 == Record.fable } })
    }

    /// A, Tue 18 Nov 23:45: the poll of 23:42 reads the week at 15 and Fable at 12, both resetting
    /// Wed 19 Nov 21:00 (`AccountNowTests`). The labelled rows follow them in the reading's order,
    /// though the reading sends them first.
    @Test("At a moment, the week picture, its sentences and the menu bar are the same, and each label has its row")
    func theAccountNow() throws {
        let words = TimeWords(timeZone: Record.zone, twelveHour: false, now: AccountNowTests.at("after-banked-reset"))
        let plainNow = AccountNow(Record.signedIn[0], readings: Record.sent[0], asked: nil, words: words)
        let labelledNow = AccountNow(Record.signedIn[0], readings: Self.withLabels, asked: nil, words: words)
        let plain = try #require(plainNow.reading), now = try #require(labelledNow.reading)

        #expect(now.week.picture.map(Drawn.init) == plain.week.picture.map(Drawn.init))
        #expect(now.week.picture?.model == Record.fable)
        #expect(now.week.sentences == plain.week.sentences)
        #expect(labelledNow.menuBar == plainNow.menuBar)
        #expect(labelledNow.menuBar.text == "85% left this week")

        #expect(now.rows.map(\.title) == ["Weekly", "Fable", "Design", "Fable"])
        #expect(Array(now.rows.prefix(2)) == plain.rows)
        #expect(now.rows.map(\.limit) == [.week, Record.fable, Self.design, Self.fableLabelled])
        let design = try AccountNowTests.read(now.rows[2]), fable = try AccountNowTests.read(now.rows[3])
        #expect([design.percent, design.resets, design.verdict] == ["40%", "resets Wed 21:00", nil])
        #expect([fable.percent, fable.resets, fable.verdict] == ["70%", "resets Wed 21:00", nil])
        #expect(now.rows[2].spoken == "Design, 40% used, resets Wed 21:00.")
        #expect(now.rows[3].spoken == "Fable, 70% used, resets Wed 21:00.")
    }

    static let reset = Date(timeIntervalSince1970: 1_763_586_000) // Wed 19 Nov 2025 21:00 UTC
    static let account = AccountID("A")

    @Test("An account whose only limit is labelled has its row, no week and the outline alone")
    func onlyLabelled() throws {
        let sent = SentReading(account: Self.account, at: Self.reset - 86_400, limits: [.init(kind: Self.design, used: 30, resets: Self.reset)])
        let now = AccountNow(Record.signedIn[0], readings: [sent], asked: nil, words: TimeWords(timeZone: Record.zone, twelveHour: false, now: sent.at))
        let read = try #require(now.reading)
        #expect(Forecast(readings: [sent.reading]).polls.isEmpty)
        #expect(read.rows.map(\.spoken) == ["Design, 30% used, resets Wed 21:00."])
        #expect(read.week.picture == nil)
        #expect(read.week.sentences.forecast == "This account has no weekly limit, so there is no week to draw.")
        #expect(now.menuBar == AccountNow.MenuBar(fill: nil, text: "its limits are on its card", spoken: "its limits are on its card"))
    }

    @Test("A labelled limit spent and read again after its reset is back, said by its label")
    func back() throws {
        let spent = Reading(account: Self.account, at: Self.reset - 3_600, limits: [
            Limit(kind: Self.design, used: Percent(basisPoints: 10_000)!, resets: ResetTime(Self.reset)),
        ])
        let read = Reading(account: Self.account, at: Self.reset + 60, limits: [
            Limit(kind: Self.design, used: Percent(basisPoints: 500)!, resets: ResetTime(Self.reset + 7 * 86_400)),
        ])
        let back = try #require(SpentLimitBack.newest(in: [spent, read]).first)
        #expect(back == SpentLimitBack(account: Self.account, limit: Self.design, spentUntil: ResetTime(Self.reset), how: .reset))
        let words = TimeWords(timeZone: Record.zone, twelveHour: false, now: read.at)
        #expect(back.sentence(account: "Personal", words: words) == "Personal's Design week is back. It reset Wed 21:00.")
    }

    @Test("One label with two periods is two limits, and a label is never the model of its name")
    func identity() {
        #expect(Limit.Kind(label: "Spark", period: .week) != Limit.Kind(label: "Spark", period: .session))
        #expect(Self.fableLabelled != Record.fable && !Self.fableLabelled.isModelWeek && Record.fable.isModelWeek)
        #expect(Limit.Kind(label: "Weekly", period: .week) != .week)
    }
}
