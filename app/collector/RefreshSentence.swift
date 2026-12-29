import Foundation
import QotaFolioModel

/// What VoiceOver speaks when a Refresh is over.
///
/// It speaks of the accounts the panel shows and of no hidden one. An account that was not read is unavailable,
/// whatever kept it from being read: a failed asking, a sign-in that ended, or an asking that has not come yet.
nonisolated enum RefreshSentence {
    static func after(shown: [AccountID], read: Set<AccountID>) -> String {
        guard !shown.isEmpty else { return "Refresh completed. No accounts are visible." }
        let unavailable = shown.count { !read.contains($0) }
        guard unavailable > 0 else { return "Usage updated" }
        return "Refresh completed with \(unavailable.formatted()) accounts unavailable; cached data shown"
    }
}
