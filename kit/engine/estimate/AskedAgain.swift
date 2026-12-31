import Foundation

/// A kept estimate at the moment it is asked for again: what was said, what its work took so far, and what decides how it is told.
///
/// It is told as an account when the loop that asked for it said that the work was over, when it is settled and nothing is worked out for it any more, when
/// the runs say that the work has ended, and when somebody asks for the account. Else it is a reading.
struct AskedAgain {
    let kept: KeptEstimate
    let account: EstimateAccount
    /// The runs that are its work. Nil once it is settled: they are looked for no more.
    let work: EstimateWork?
    /// Whether the loop that asked for it said that its work was over.
    let isSaidOver: Bool
    /// When it said so, and what that leaves out of the work, while the estimate is open. Nil when it leaves out nothing.
    private var leftOut: (overAt: Date, launched: [EstimateAccount.Who], messages: Int)?
    /// Whether whoever asks says that it is over, and so asks for the account. His word counts when he is the loop that asked for the estimate.
    var isAccountAsked = false
    /// The estimates that the same loop asked for after it, by their numbers.
    var later: [(number: Int, at: Date)] = []

    /// One that is worked out from the runs.
    init(_ work: EstimateWork, among pieces: WorkPieces) {
        (kept, account, self.work, isSaidOver) = (work.kept, EstimateAccount(work, among: pieces), work, work.overAt != nil)
        let since = work.leftOut(among: pieces)
        if let overAt = work.overAt, !since.launched.isEmpty || since.messages > 0 { leftOut = (overAt, EstimateAccount.Who.of(since.launched), since.messages) }
    }

    /// A settled one.
    init(_ kept: KeptEstimate, _ account: EstimateAccount?, isSaidOver: Bool) {
        (self.kept, self.account, work, self.isSaidOver) = (kept, account ?? EstimateAccount(ofNothingFor: kept), nil, isSaidOver)
    }

    var isSettled: Bool { work == nil }
    var isAccount: Bool { isSettled || isSaidOver || isAccountAsked || work!.hasEnded }

    /// What the word that the work was over leaves out, because one that came too early makes the estimate teach a part of its work. Without the word, that it was
    /// not said, where an account would else pass for one that teaches. Somebody else than the conversation that asked may read it, so it is named and not addressed.
    func word(_ accounts: EstimateAccounts) -> [String] {
        if let (overAt, launched, messages) = leftOut {
            let isOne = launched.reduce(messages) { $0 + $1.agents } == 1
            let what = FitText.list([launched.isEmpty ? nil : KeptWords.who(launched), messages == 0 ? nil : KeptWords.messages(messages)].compactMap(\.self))
            return ["The conversation that asked said at \(accounts.time(overAt, after: accounts.words.now)) that the work was over, so \(what) since then \(isOne ? "is" : "are") not counted."
                + " If \(isOne ? "it is" : "they are") of this work, it can say with the number that it is not over."]
        }
        if isSaidOver { return [] }
        if isSettled { return ["The conversation that asked did not say that its work was over before this estimate was finished with."] }
        return isAccountAsked ? ["The conversation that asked has not said that its work is over."] : []
    }

    /// "Estimate 14 was asked for by the same conversation at 15:10, so what was launched since can be of that one." An account says it when something of its
    /// work began since.
    func others(_ accounts: EstimateAccounts) -> [String] {
        guard let first = later.first, !isAccount || work?.all.contains(where: { $0.startedAt >= first.at }) ?? false else { return [] }
        let at = accounts.time(first.at, after: accounts.words.now), numbers = FitText.list(later.map { "\($0.number)" })
        return [later.count == 1 ? "Estimate \(numbers) was asked for by the same conversation at \(at), so what was launched since can be of that one."
            : "Estimates \(numbers) were asked for by the same conversation, the first of them at \(at), so what was launched since can be of those."]
    }
}
