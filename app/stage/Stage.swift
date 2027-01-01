#if DEBUG
import Foundation
import Kit
import Store

/// The stage: the real wiring of the app, run on a recording in place of the Mac. The runtime takes
/// its parts where it would take the Mac's: the player as the one transport under the endpoint guard,
/// the item store in memory under the vault, and the app's clock at the recording's moment. The store
/// is the lane's own, seeded from the recording through the Recorder's own calls.
public nonisolated final class Stage: Sendable {
    public let recording: Recording
    public let clock: StageClock
    public let player: Player
    /// The sign-ins of the recording, as the vault keeps them, new at every launch.
    public let itemStore: InMemoryItemStore
    /// Whether this launch seeded the store, the lane's first.
    public let seeded: Bool

    /// Why the stage does not start, in a sentence that says what to do.
    public struct Refused: Error, CustomStringConvertible {
        public let description: String
    }

    private init(recording: Recording, clock: StageClock, player: Player, itemStore: InMemoryItemStore, seeded: Bool) {
        (self.recording, self.clock, self.player, self.itemStore, self.seeded) = (recording, clock, player, itemStore, seeded)
    }

    /// The accounts the recording hides, by their ids.
    public var hidden: Set<AccountID> {
        Set(recording.accounts.filter(\.hidden).map { StageAccount.id(recording: recording.name, account: $0.name) })
    }

    /// Opens the stage on the recording in `folder`, over the store at `store`. The lane's first
    /// launch seeds the store and starts the clock at the moment, when the Mac's clock says `macNow`;
    /// a later launch runs on the store and the clock the first one left. `say` hears what the stage
    /// and the player do, a line each.
    public static func open(recording folder: URL, store: URL, macNow: Date, say: @escaping @Sendable (String) -> Void) async throws -> Stage {
        let recording = try Recording.read(folder: folder)
        let clockFile = StageClock.file(besideStore: store)
        let clock: StageClock
        let seeded: Bool
        switch try StageClock.read(clockFile) {
        case let kept? where kept.recording == recording.name:
            (clock, seeded) = (kept, false)
        case let kept?:
            throw Refused(description: "The lane holds the store of the recording \(kept.recording), not \(recording.name). Run qfv clean first.")
        case nil:
            guard !FileManager.default.fileExists(atPath: store.path) else {
                throw Refused(description: "The lane holds a store no stage seeded, at \(store.path). Run qfv clean first.")
            }
            clock = StageClock(recording: recording.name, moment: recording.moment, zone: recording.zone.identifier, started: macNow)
            try await seed(recording, into: store)
            try clock.write(clockFile)
            seeded = true
        }
        let stage = Stage(recording: recording, clock: clock, player: Player(recording: recording, say: say),
                          itemStore: try InMemoryItemStore(seeding: signIns(of: recording)), seeded: seeded)
        let moment = ISO8601DateFormatter.string(from: clock.moment, timeZone: recording.zone, formatOptions: [.withInternetDateTime])
        say("QF_STAGE recording=\(recording.name) moment=\(moment) zone=\(clock.zone) store=\(seeded ? "seeded" : "kept")")
        for account in recording.accounts {
            say("QF_ACCOUNT \(account.name) \(StageAccount.id(recording: recording.name, account: account.name).rawValue)")
        }
        return stage
    }

    /// Writes the recording's accounts and their history into a new store, through the Recorder: the
    /// accounts as the catalog keeps them, and each reading of the history as the asking that read it.
    static func seed(_ recording: Recording, into store: URL) async throws {
        try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        let recorder = try Recorder(file: store)
        defer { try? recorder.close() }
        var accounts = recording.accounts.enumerated().map { order, account in
            Kit.Account(id: id(recording, account), provider: account.provider,
                        name: account.name, order: order, status: .connected, identity: nil)
        }
        if recording.listIsUnreadable {
            accounts.append(Kit.Account(id: AccountID("no UUID"), provider: .anthropic, name: "Damaged", order: accounts.count,
                                        status: .connected, identity: nil))
        }
        // A recording with no account is a store that never held one, as on a first launch: an empty
        // list would be one whose accounts were all removed.
        guard !accounts.isEmpty else { return }
        try await recorder.setAccounts(accounts)
        for account in recording.accounts {
            for reading in account.history {
                try await recorder.record(Asking(account: id(recording, account), at: reading.at, trigger: .scheduled,
                                                 took: .zero, outcome: .reading(reading)), answer: nil)
            }
        }
    }

    /// Each account's sign-in, and each sign-in no account names, in the shape its provider's grant has. A
    /// sign-in that names no expiry runs out eight hours after the moment where its provider's grant always
    /// says one, and one that names no account carries its name where its provider's grant carries one.
    static func signIns(of recording: Recording) -> [SeededSignIn] {
        let named = recording.accounts.compactMap { account in account.signIn.map { (account.name, account.provider, $0) } }
        let unnamed = recording.unnamedSignIns.map { ($0.name, $0.provider, $0.signIn) }
        return (named + unnamed).map { name, provider, signIn in
            let shape = ProviderSignIn.of(provider).token
            return SeededSignIn(
                account: StageAccount.id(recording: recording.name, account: name),
                revision: StageAccount.revision(recording: recording.name, account: name),
                receivedAt: signIn.received, provider: provider, access: signIn.access, refresh: signIn.refresh,
                expiresAt: signIn.expires ?? (shape.alwaysExpires ? recording.moment.addingTimeInterval(8 * 3600) : nil),
                providerAccount: shape.accountKey == nil ? nil : signIn.account ?? name)
        }
    }

    private static func id(_ recording: Recording, _ account: Recording.Account) -> AccountID {
        StageAccount.id(recording: recording.name, account: account.name)
    }
}
#endif
