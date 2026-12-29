import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// The pace of an account that sessions report work on. Every expected time is worked by hand from the rule: a
/// marked account is due at the latest of the mark, its newest reading plus 180 seconds (its provider's fresh time
/// when that is longer), its last asking plus 180 seconds, and the end of any wait; the asking is the pace's own,
/// and the mark is spent when an asking begins. An unmarked account keeps the cadence of `AdaptiveCadence`, and asks nothing while the
/// displays are dark.
@Suite("The pace of an account at work")
struct WorkTests {
    /// An account of `provider` asked at 0 s, whose reading came at `read`.
    static func asked(read: Int, provider: Provider = .anthropic) -> AccountPace {
        var pace = AccountPace(provider: provider)
        pace.asked(Due(at: Rehearsal.instant(0), trigger: .accountAdded, tolerance: .zero), at: Rehearsal.instant(0))
        pace.settled(.reading(resets: []), at: Rehearsal.instant(read))
        return pace
    }

    @Test func `a mark while the reading is 60 seconds old gives one asking, when the reading turns 180 seconds old`() {
        var account = Rehearsal(pace: Self.asked(read: 2), at: 2)
        account.run(to: 62)
        account.mark()
        account.run(to: 1_000)
        #expect(account.askings == [.init(at: 182, trigger: .work)])
    }

    @Test func `a mark while the reading is 400 seconds old gives an asking at once`() {
        var account = Rehearsal(pace: Self.asked(read: 2), at: 2)
        account.run(to: 402)
        account.mark()
        account.run(to: 1_000)
        #expect(account.askings == [.init(at: 402, trigger: .work)])
    }

    /// The answers come at once, so each reading is as old as its asking. The mark at 600 s is the last, and is
    /// spent at 720 s.
    @Test func `marks every 10 seconds for 10 minutes give askings exactly 180 seconds apart`() {
        var account = Rehearsal(pace: Self.asked(read: 0))
        for second in stride(from: 10, through: 600, by: 10) {
            account.run(to: second)
            account.mark()
        }
        account.run(to: 1_500)
        #expect(account.askings == [180.0, 360, 540, 720].map { .init(at: $0, trigger: .work) })
    }

    /// The first asking begins at 0 s and its answer comes at 2 s. The mark at 1 s came after the asking began, so
    /// it is not spent: the account is due again when that reading is 180 seconds old.
    @Test func `a mark that arrives during a request gives one more asking 180 seconds after its reading`() {
        var account = Rehearsal(pace: AccountPace(provider: .anthropic), takes: .seconds(2))
        account.attend(.accountAdded)
        account.run(to: 1)
        #expect(account.isAsking)
        account.mark()
        account.run(to: 1_000)
        #expect(account.askings == [.init(at: 0, trigger: .accountAdded), .init(at: 182, trigger: .work)])
    }

    @Test func `with the displays dark, a marked account is asked and an unmarked one is not`() {
        var marked = Rehearsal(pace: Self.asked(read: 2), at: 2)
        var unmarked = Rehearsal(pace: Self.asked(read: 2, provider: .openai), at: 2)
        marked.change { $0.isDark = true }
        unmarked.change { $0.isDark = true }
        marked.run(to: 300)
        marked.mark()
        unmarked.run(to: 300)
        unmarked.attend(.manual)
        marked.run(to: 7_200)
        unmarked.run(to: 7_200)
        #expect(marked.askings == [.init(at: 300, trigger: .work)])
        #expect(unmarked.askings == [])
        #expect(unmarked.due == nil)
    }

    /// A refusal at 2 s asked for ten minutes, so its wait ends at 602 s. Unmarked, the pace would ask at 1,800 s,
    /// half an hour after the last asking.
    @Test func `a mark during a refusal's wait gives an asking at the wait's end and not before`() {
        var pace = AccountPace(provider: .anthropic)
        pace.asked(Due(at: Rehearsal.instant(0), trigger: .manual, tolerance: .zero), at: Rehearsal.instant(0))
        pace.settled(.refused(retryAfter: .seconds(600)), at: Rehearsal.instant(2))
        var account = Rehearsal(pace: pace, at: 2)
        account.run(to: 100)
        account.mark()
        account.run(to: 601)
        #expect(account.askings == [])
        account.run(to: 1_000)
        #expect(account.askings == [.init(at: 602, trigger: .work)])
    }

    /// A ChatGPT account's reading is fresh for five minutes, so a mark at 62 s waits until the reading of 2 s is
    /// 300 seconds old.
    @Test func `a mark never asks before the provider's own fresh time`() {
        var account = Rehearsal(pace: Self.asked(read: 2, provider: .openai), at: 2)
        account.run(to: 62)
        account.mark()
        account.run(to: 1_000)
        #expect(account.askings == [.init(at: 302, trigger: .work)])
    }

    /// The panel never opened, so the cadence asks half an hour after the last asking: at 1,800 s, 1,798 s after the
    /// reading came, with a tenth of that as leeway.
    @Test func `an unmarked account keeps the cadence`() {
        let account = Rehearsal(pace: Self.asked(read: 2), at: 2)
        #expect(account.due == Due(at: Rehearsal.instant(1_800), trigger: .scheduled, tolerance: .milliseconds(179_800)))
    }

    @Test func `while the Mac sleeps nothing is due, marked or not, and after it wakes the mark is asked`() {
        var account = Rehearsal(pace: Self.asked(read: 2), at: 2)
        account.change { $0.isAsleep = true }
        account.run(to: 300)
        account.mark()
        #expect(account.due == nil)
        account.run(to: 900)
        account.change { $0.isAsleep = false }
        account.run(to: 1_000)
        #expect(account.askings == [.init(at: 900, trigger: .work)])
    }
}
