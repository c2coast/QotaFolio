import Darwin
import Foundation

/// Ends this process, with a sentence, when its work takes too long or too much memory. The engine has no public way to stop a
/// script that runs, and a process of `qota board` does nothing else. A page of a stranger's work can be as hard to read as his
/// script is to play, so the command and the player each have one.
nonisolated struct BoardWatch {
    private let timer: any DispatchSourceTimer

    /// - `spent`: the seconds so far. `end` is told which of the two limits was passed.
    init(seconds: Double, megabytes: Int, spent: @escaping @Sendable () -> Double, end: @escaping @Sendable (Limit) -> Never) {
        timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(20))
        timer.setEventHandler {
            if spent() > seconds { end(.time) }
            if Self.footprint() > megabytes << 20 { end(.memory) }
        }
        timer.resume()
    }

    enum Limit { case time, memory }

    func end() { timer.cancel() }

    /// What this process has computed, in seconds. It does not grow while the process waits for a player or for git.
    @Sendable static func computed() -> Double {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }

    /// The memory of this process, as Activity Monitor says it.
    private static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let got = withUnsafeMutablePointer(to: &info) { info in
            info.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return got == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }
}
