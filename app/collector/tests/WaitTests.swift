import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// The waits a refusal and a failure put an account under, and what a network that comes back may do during them.
/// The panel is open, so the cadence alone would ask every 180 seconds and each wait shows as the time of the next
/// asking. Every answer comes at once. Every expected time is worked by hand from the rules:
/// - a refusal that names no wait earns 300 seconds, and each one after it half as much again as the one before,
///   up to 1,800; an hour with no such refusal starts the growth again;
/// - the n-th failure in a row waits 180 seconds doubled n - 1 times;
/// - a network that comes back may ask through a failure's wait once in a streak, and never through a refusal's.
@Suite("The waits after a refusal or a failure")
struct WaitTests {
    /// An account whose panel is open, asked for at 0 s by a Refresh, whose askings come to `answer`.
    static func refreshed(_ answer: @escaping (PollInstant) -> Answer) -> Rehearsal {
        var account = Rehearsal(pace: AccountPace(provider: .anthropic))
        account.answer = answer
        account.change { $0.isPanelVisible = true }
        account.attend(.manual)
        return account
    }

    /// An account refused twice with no wait named, at 0 s and at 300 s, so the next such refusal earns 675 s.
    static func refusedTwice() -> AccountPace {
        var pace = AccountPace(provider: .anthropic)
        for second in [0, 300] {
            pace.asked(Due(at: Rehearsal.instant(second), trigger: .manual, tolerance: .zero), at: Rehearsal.instant(second))
            pace.settled(.refused(retryAfter: nil), at: Rehearsal.instant(second))
        }
        return pace
    }

    /// The waits are 300, 450, 675, 1,012.5 and 1,518.75 seconds, and then 1,800 where 2,278.125 would come.
    @Test func `refusals that name no wait make the account wait 300 seconds, then half as much again each time, up to 1,800`() {
        var account = Self.refreshed { _ in .refused(retryAfter: nil) }
        account.run(to: 7_600)
        #expect(account.askings == [.init(at: 0, trigger: .manual)]
            + [300, 750, 1_425, 2_437.5, 3_956.25, 5_756.25, 7_556.25].map { .init(at: $0, trigger: .scheduled) })
    }

    /// The account is asked at 3,900 s, an hour after its last asking and its last refusal.
    @Test func `a refusal an hour after the last one waits 300 seconds again`() {
        var account = Rehearsal(pace: Self.refusedTwice(), at: 3_900)
        account.answer = { _ in .refused(retryAfter: nil) }
        account.change { $0.isPanelVisible = true }
        account.run(to: 4_600)
        #expect(account.askings == [3_900.0, 4_200].map { .init(at: $0, trigger: .scheduled) })
    }

    /// The same account asked a second sooner: the refusal at 3,899 s waits 675 s.
    @Test func `a refusal less than an hour after the last one keeps the growth`() {
        var account = Rehearsal(pace: Self.refusedTwice(), at: 3_899)
        account.answer = { _ in .refused(retryAfter: nil) }
        account.change { $0.isPanelVisible = true }
        account.run(to: 4_600)
        #expect(account.askings == [3_899.0, 4_574].map { .init(at: $0, trigger: .scheduled) })
    }

    /// Every asking fails. The failure at 0 s waits 180 s, the one at 180 s waits 360 s, to 540 s. The network comes
    /// back at 400 s and asks; that asking fails too and waits 720 s, to 1,120 s. The network comes back again at
    /// 700 s, in the same streak, and asks nothing.
    @Test func `a network that comes back during a failure's wait asks once in a streak`() {
        var account = Self.refreshed { _ in .failed }
        account.run(to: 400)
        account.attend(.networkRestored)
        account.run(to: 700)
        account.attend(.networkRestored)
        account.run(to: 1_200)
        #expect(account.askings == [.init(at: 0, trigger: .manual), .init(at: 180, trigger: .scheduled),
                                    .init(at: 400, trigger: .networkRestored), .init(at: 1_120, trigger: .scheduled)])
    }

    /// The refusal at 0 s asks for ten minutes. The network comes back at 300 s and asks nothing; the account is
    /// asked when the wait ends, at 600 s.
    @Test func `a network that comes back during a refusal's wait asks nothing`() {
        var account = Self.refreshed { $0 == Rehearsal.instant(0) ? .refused(retryAfter: .seconds(600)) : .reading(resets: []) }
        account.run(to: 300)
        account.attend(.networkRestored)
        account.run(to: 700)
        #expect(account.askings == [.init(at: 0, trigger: .manual), .init(at: 600, trigger: .scheduled)])
    }
}
