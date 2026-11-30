import Foundation
import Network

@MainActor final class SystemNetworkPathMonitor: NetworkPathMonitoring {
    let statusUpdates: AsyncStream<Bool>

    private let monitor: NWPathMonitor
    private let queue: DispatchQueue
    private let continuation: AsyncStream<Bool>.Continuation
    private var started = false

    init() {
        let monitor = NWPathMonitor()
        let (updates, continuation) = AsyncStream<Bool>.makeStream(
            bufferingPolicy: .unbounded
        )
        self.monitor = monitor
        self.queue = DispatchQueue(
            label: "net.c2coast.QotaFolio.polling.path",
            qos: .utility
        )
        self.statusUpdates = updates
        self.continuation = continuation

        monitor.pathUpdateHandler = { path in
            let satisfied = path.status == .satisfied
            switch continuation.yield(satisfied) {
            case .enqueued, .dropped, .terminated:
                break
            @unknown default:
                break
            }
        }
    }

    func start() {
        guard !started else { return }
        started = true
        monitor.start(queue: queue)
    }

    func cancel() {
        guard started else {
            continuation.finish()
            return
        }
        started = false
        monitor.pathUpdateHandler = nil
        monitor.cancel()
        continuation.finish()
    }

    deinit {
        continuation.finish()
        monitor.cancel()
    }
}
