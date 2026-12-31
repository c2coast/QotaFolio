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
    /// Whether whoever asks says that it is over, and so asks for the account. His word counts when he is the loop that asked for the estimate.
    var isAccountAsked = false
    /// The estimates that the same loop asked for after it, by their numbers.
    var later: [(number: Int, at: Date)] = []

    /// One that is worked out from the runs.
    init(_ work: EstimateWork, among pieces: WorkPieces) {
        (kept, account, self.work, isSaidOver) = (work.kept, EstimateAccount(work, among: pieces), work, work.overAt != nil)
    }

    /// A settled one.
    init(_ kept: KeptEstimate, _ account: EstimateAccount?, isSaidOver: Bool) {
        (self.kept, self.account, work, self.isSaidOver) = (kept, account ?? EstimateAccount(ofNothingFor: kept), nil, isSaidOver)
    }

    var isSettled: Bool { work == nil }
    var isAccount: Bool { isSettled || isSaidOver || isAccountAsked || work!.hasEnded }

    /// That the word was never said, where an account would else pass for one that teaches.
    var word: [String] {
        if isSaidOver { return [] }
        if isSettled { return ["The conversation that asked never said that its work was over."] }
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
