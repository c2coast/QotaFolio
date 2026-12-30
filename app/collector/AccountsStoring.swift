import Foundation
import Kit
import Observation

/// The Refresh a person asked for. Each has an `id` of its own, so the panel speaks of each one once.
public nonisolated enum ManualRefreshActivity: Equatable, Sendable {
  case inProgress(id: UInt64)
  /// Every account's part has ended. `read` is every account whose last asking brought a reading, as it stood at
  /// that moment, whether or not this Refresh asked it.
  case completed(id: UInt64, read: Set<AccountID>)
}

@MainActor public protocol AccountsStoring: AnyObject, Observable {
  /// Whether the store holds an account, asked or not, as the last `reconcile` left it. Not observed: a menu asks it
  /// as it opens.
  var hasAccount: Bool { get }
  var isPanelVisible: Bool { get }
  var manualRefresh: ManualRefreshActivity? { get }
  /// Each account's readings as sent, the newest poll last, as the record reads them from the store after
  /// every recorded asking that added a reading, bounded to what the Engine reads of the week in
  /// force. Empty until the store is first read.
  ///
  /// A view says an account at a moment by building `AccountNow(_:readings:asked:words:)` from the
  /// account, these and its newest asking, with the panel's own time, because the words depend on the
  /// moment: "today", a reset that has passed.
  var readings: AccountReadings { get }
  /// Each account's newest asking, as the store holds it: read when the store opens and replaced as
  /// each asking is recorded. An account the app has not yet asked has none, and nor has one that was
  /// just signed in again, until its next asking.
  var askings: AccountAskings { get }
  func start()
  func stop()
  /// A reconnect starts the account's asking afresh and keeps its history. Only the reconnect rule
  /// forgets the history, through `forgetHistory`. An account that is no longer in the list is asked no more and its
  /// readings leave what is published. The write of the list deletes them from the store.
  func reconcile(accounts: [Account], reauthenticated: [AccountID: CredentialRevision])
  /// Removes an account's history, its readings, its askings and their answers, from the store and
  /// from what is published. `Reconnect.settle` calls it when a sign-in is another account's. It takes
  /// its place among the store's writes at the call, waits for `after`, and runs `then` once the
  /// forgetting is kept; a forgetting the store did not keep never runs `then`.
  func forgetHistory(_ id: AccountID, after: @escaping @MainActor @Sendable () async -> Void, then: @escaping @MainActor () -> Void)
  func setPanelVisible(_ visible: Bool)
  /// Sessions report work on these accounts: each one the store asks is asked as soon as its newest
  /// reading is 180 seconds old, until an asking begins. An account the store does not ask is left alone.
  func reportWork(on accounts: Set<AccountID>)
  func requestRefreshAll()                 // the panel footer's Refresh — the manual cohort
  func requestRefresh(_ id: AccountID) }

public extension AccountsStoring {
  /// Whether a refresh the person asked for is running.
  var isRefreshing: Bool {
    if case .inProgress? = manualRefresh { true } else { false }
  }

  /// Whether Refresh can be pressed: there is an account, and no refresh is running. The panel's
  /// footer and the batteries' menu both ask this.
  func canRefresh(hasAccount: Bool) -> Bool { hasAccount && !isRefreshing }
}
