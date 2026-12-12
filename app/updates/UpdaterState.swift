import Foundation
import Kit

/// What the updater holds of itself, as values, and Kit's `Updating` made from it at a moment it is handed.
///
/// A look that fails once says nothing: a Mac that wakes before its network does fails its first look, and the next
/// one succeeds. The value says `failing` only when the looks have failed for more than a day: from the first look
/// that failed after the last that succeeded, or after the start, to now. A look that succeeds ends the run.
nonisolated struct UpdaterState: Equatable {
    /// The failed looks since the last that succeeded: when the first of them ended, and the newest's words.
    struct Failure: Equatable {
        var since: Date
        var words: String
    }

    /// This copy runs from a read-only place, a disk image or a translocated copy, and cannot replace itself.
    var readOnly: Bool
    /// "Update QotaFolio automatically": Sparkle's automatic looks and automatic download, both on or both off.
    var automatic: Bool
    /// Sparkle's words when it refused to start, or none while it runs.
    var refusal: String?
    private(set) var failure: Failure?

    init(readOnly: Bool, automatic: Bool, refusal: String? = nil) {
        (self.readOnly, self.automatic, self.refusal) = (readOnly, automatic, refusal)
    }

    /// A look ended at a moment: with no words when it succeeded, or with Sparkle's words for why it failed.
    mutating func looked(failing words: String?, at moment: Date) {
        failure = words.map { Failure(since: failure?.since ?? moment, words: $0) }
    }

    /// Whether this copy updates itself at a moment. Each state is said before the ones after it: a copy that cannot
    /// replace itself is `readOnly` whatever its switch says, and a copy switched off is `off` whatever its looks did.
    func updating(at now: Date) -> Updating {
        if readOnly { return .readOnly }
        if !automatic { return .off }
        if let refusal { return .failing(refusal) }
        if let failure, now.timeIntervalSince(failure.since) > 24 * 60 * 60 { return .failing(failure.words) }
        return .automatic
    }
}
