import Foundation
import Observation
import QotaFolioCore

@MainActor public protocol AccountsStoring: AnyObject, Observable {
  var snapshots: [AccountID: UsageSnapshot] { get }
  var pollStatus: [AccountID: AccountPollStatus] { get }
  var isPanelVisible: Bool { get }
  var manualRefresh: ManualRefreshActivity? { get }
  /// Whether quota updates are still running for this run of the app.
  ///
  /// Observed, because the panel renders it. The engine can close itself permanently, and every
  /// surface that offers a refresh — the footer button, the status menu's Refresh Now, the card —
  /// has to read that fact instead of calling into a store that returns without doing anything.
  var usageUpdates: UsageUpdatesState { get }
  /// Each account's readings, the newest poll last, as the record reads them from the store after
  /// every recorded asking that added a reading, bounded to what the Engine reads of the week in
  /// force. Empty until the store is first read.
  ///
  /// A view says an account at a moment by building `AccountNow(readings:asked:words:)` from them
  /// and the account's newest asking, with the panel's own time, because the words depend on the
  /// moment: "today", a reset that has passed.
  var readings: AccountReadings { get }
  /// Each account's newest asking, as the store holds it: read when the store opens and replaced as
  /// each asking is recorded. An account the app has not yet asked has none.
  var askings: AccountAskings { get }
  func start()
  func stop()
  /// A reconnect resets an account's polling lineage and keeps its history. Only the reconnect rule
  /// forgets the history, through `forgetHistory`, and a removal does.
  func reconcile(accounts: [AccountConfig], reauthenticated: [AccountID: CredentialRevision])
  /// Removes an account's history, its readings, its askings and their answers, from the store and
  /// from what is published. `Reconnect.settle` calls it when a sign-in is another account's. It takes
  /// its place among the store's writes at the call, waits for `after`, and runs `then` once the
  /// forgetting is kept; a forgetting the store did not keep never runs `then`.
  func forgetHistory(_ id: AccountID, after: @escaping @MainActor @Sendable () async -> Void, then: @escaping @MainActor () -> Void)
  func setPanelVisible(_ visible: Bool)
  func requestRefreshAll()                 // the panel footer's Refresh — the manual cohort
  func requestRefresh(_ id: AccountID) }
