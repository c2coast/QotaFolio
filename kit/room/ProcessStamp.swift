/// One process for as long as it lives: its id, and when the kernel says it started. The system gives an ended
/// process's id to a later one, which started at another time, so a stamp never names another process.
public nonisolated struct ProcessStamp: Hashable, Sendable {
    public let pid: Int32
    /// In microseconds since 1970.
    public let started: Int64

    public init(pid: Int32, started: Int64) {
        (self.pid, self.started) = (pid, started)
    }
}
