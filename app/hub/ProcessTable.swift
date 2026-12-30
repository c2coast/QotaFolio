import Darwin
import Kit

/// What the kernel says of a process: which one is at the other end of a socket, its parents, its arguments,
/// when it started, and whether it still runs.
public nonisolated enum ProcessTable {
    static func peer(of fd: Int32) -> Int32? {
        var pid: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        return getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0 && pid > 0 ? pid : nil
    }

    /// The process and its parents, nearest first, up to launchd and without it.
    static func ancestors(of pid: Int32) -> [Int32] {
        var chain = [pid]
        while chain.count < 64, let parent = info(chain[chain.count - 1])?.kp_eproc.e_ppid, parent > 1 {
            chain.append(parent)
        }
        return chain
    }

    /// False once the process is ending, and while it has ended and waits for its parent to collect it.
    static func alive(_ pid: Int32) -> Bool {
        guard let info = info(pid) else { return false }
        return info.kp_proc.p_stat != SZOMB && info.kp_proc.p_flag & P_WEXIT == 0
    }

    /// The process with this id now, by when it started. Nil when there is none.
    public static func stamp(of pid: Int32) -> ProcessStamp? {
        guard let began = info(pid)?.kp_proc.p_starttime else { return nil }
        return ProcessStamp(pid: pid, started: Int64(began.tv_sec) * 1_000_000 + Int64(began.tv_usec))
    }

    /// The arguments the process was started with, its program first, as `ps` shows them. Nil when the
    /// kernel does not say, as for another user's process.
    static func arguments(of pid: Int32) -> [String]? {
        var name: [Int32] = [CTL_KERN, KERN_ARGMAX]
        var most: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctl(&name, 2, &most, &size, nil, 0) == 0, most > 0 else { return nil }
        // The count of the arguments, the program's path and its padding, then each argument and the environment.
        var bytes = [UInt8](repeating: 0, count: Int(most))
        size = bytes.count
        name = [CTL_KERN, KERN_PROCARGS2, pid]
        guard sysctl(&name, 3, &bytes, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        let count = bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var at = MemoryLayout<Int32>.size
        while at < size, bytes[at] != 0 { at += 1 }
        while at < size, bytes[at] == 0 { at += 1 }
        var arguments: [String] = []
        while arguments.count < count, at < size {
            let start = at
            while at < size, bytes[at] != 0 { at += 1 }
            arguments.append(String(decoding: bytes[start ..< at], as: UTF8.self))
            at += 1
        }
        return arguments.count == count ? arguments : nil
    }

    private static func info(_ pid: Int32) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info
    }
}
