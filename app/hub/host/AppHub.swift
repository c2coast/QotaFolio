import Foundation
import Hub
import Kit
import OSLog

/// The app's hub. The app holds it while it holds its single-instance lease: it starts beside the runtime and
/// stops at an ordinary termination, which removes the socket's file. A crash leaves the file, and the next
/// start removes it. A lane holds one too, on its own identity's socket.
///
/// A hub that cannot start is logged, and the app runs on without the Room: a person's usage never depends
/// on it. The app's framework compiles this file, so the framework links the library Hub, and with it the
/// one copy of Kit the app holds.
@MainActor
public final class AppHub {
    /// The newest deck of every session, after each change of the Room: a post, a session's end, an ended agent's
    /// leaving and the hub's stop, which leaves none. A session that is not in a value has no deck. It keeps only
    /// the newest value that nobody has read: each holds every session, so a reader slower than the changes skips old
    /// values and misses no change. One reader iterates it.
    public let decks: AsyncStream<[Deck]>
    private let hub: Hub
    private let log: Logger
    private var starting: Task<Void, Never>?

    /// `posted` is called on the main actor for each post the hub accepted, with the week of the session that posted.
    /// `spent` is called in a task of its own, off the main actor, with what a post the hub accepted spent and the runs
    /// it says, stamped with the hub's clock: the record keeps the same rows in whichever order two calls end. Each row
    /// of a post, and each entry of its `work`, that the hub skipped because it did not read is logged. `health`
    /// writes the Health list's text, given the week of each session in the Room, for each `GET /v1/health`. The facts it reads are the main actor's,
    /// so the hub awaits it in a task and its queue never waits for the main actor: the quit stops the hub whatever a
    /// request is doing. `deck` takes what a person typed after `/deck`, with the process that leads his session's
    /// room, and answers the sentence he reads. It is awaited in the same way. `estimate` answers a request for an estimate, with who
    /// asks as the Room knows him. It is awaited off the main actor, because it reads the record and works for a part of a second.
    public init(socket: URL, subsystem: String, posted: @escaping @MainActor @Sendable (SessionWeek) -> Void = { _ in },
                spent: @escaping @Sendable (Spent) async -> Void,
                health: (@MainActor @Sendable ([SessionWeek]) -> String)? = nil,
                deck: (@MainActor @Sendable (DeckWord, ProcessStamp) -> String)? = nil,
                estimate: (@Sendable (EstimateAsk, AskingLoop?) async -> EstimateAnswer)? = nil) {
        let log = Logger(subsystem: subsystem, category: "hub")
        // Fed in order from the hub's queue, so the newest value is always the newest deck.
        let (decks, told) = AsyncStream.makeStream(of: [Deck].self, bufferingPolicy: .bufferingNewest(1))
        self.decks = decks
        hub = Hub(socket: socket, posted: { week in Task { @MainActor in posted(week) } }, spent: { cost in Task { await spent(cost) } }, refused: { row in
            // An agent's id is Claude Code's, and the reason names a field and a number, so neither is private.
            log.error("The hub skipped a part of a post that did not read, of agent \(row.id ?? "with no id", privacy: .public): \(row.why, privacy: .public)")
        }, changed: { told.yield($0) }, health: health.map { health in
            { @Sendable weeks in await MainActor.run { health(weeks) } }
        }, deck: deck.map { deck in
            { @Sendable word, process in await MainActor.run { deck(word, process) } }
        }, estimate: estimate)
        self.log = log
    }

    /// Starts the hub on its own queue, and returns at once.
    public func start() {
        guard starting == nil else { return }
        starting = Task { [hub, log] in
            do throws(HubError) {
                try await hub.start()
                log.notice("The hub answers on its socket.")
            } catch {
                // The path holds the user's name, so the log says only its length.
                let why = switch error {
                case .tooLong(_, let bytes): "its socket's path is \(bytes) bytes, and a socket's path holds at most 103"
                case .failed(let call, let errno): "\(call) failed: \(String(cString: strerror(errno)))"
                }
                log.error("The hub did not start, and the app runs without the Room: \(why, privacy: .public).")
            }
        }
    }

    /// The process with this id now, as the kernel says it, for the Deck's switch. The app's shell links no library of
    /// the hub's, so it asks here.
    public nonisolated static func stamp(of pid: Int32) -> ProcessStamp? { ProcessTable.stamp(of: pid) }

    /// The week of each session in the Room now, for the Health list that Settings shows.
    public func weeks() async -> [SessionWeek] {
        await hub.weeks
    }

    /// Stops the hub once its start has ended.
    public func stop() async {
        await starting?.value
        await hub.stop()
    }
}
