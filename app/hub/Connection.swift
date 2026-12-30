import Darwin
import Dispatch

/// One caller's connection to the hub: its serial number, its descriptor, the process at its other end, what it has
/// sent of a request and what is still to be written to it. Kept by the hub and touched only on the hub's queue.
nonisolated final class Connection {
    /// The hub's count of connections when it took this one. The system gives a closed connection's descriptor to the
    /// next, and the allocator its freed address, so only this number names a connection across a wait.
    let serial: UInt64
    let fd: Int32
    let pid: Int32
    var wire = Wire()
    var outbox: [UInt8] = []
    /// Set when the hub refused a request: the connection closes once the refusal is written.
    var closing = false
    /// Set while the host's answer is awaited for this connection, and the requests that came meanwhile, in order.
    var awaiting = false
    var held: [Request] = []

    /// Its cancel handler closes the descriptor.
    private let reader: any DispatchSourceRead
    /// Made the first time the socket would not take a whole answer, and suspended while nothing waits.
    private var writer: (any DispatchSourceWrite)?
    private var armed = false

    init(serial: UInt64, fd: Int32, pid: Int32, reader: any DispatchSourceRead) {
        self.serial = serial
        self.fd = fd
        self.pid = pid
        self.reader = reader
    }

    /// Watches for room to write, or stops watching.
    func writing(_ on: Bool, queue: DispatchSerialQueue, _ writable: @escaping @Sendable () -> Void) {
        guard on != armed else { return }
        armed = on
        guard let writer else {
            let source = DispatchSource.makeWriteSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler(handler: writable)
            writer = source
            return source.resume()
        }
        on ? writer.resume() : writer.suspend()
    }

    /// Cancels its sources and so closes its descriptor. The descriptor closes only once no source watches
    /// it, so the writer is cancelled first and the reader after it.
    func cancel() {
        let reader = reader
        guard let writer else { return reader.cancel() }
        writer.setCancelHandler { @Sendable in reader.cancel() }
        if !armed { writer.resume() }
        writer.cancel()
    }
}
