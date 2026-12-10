import Darwin

/// What the kernel says of a process: which one is at the other end of a socket, its parents, and whether
/// it still runs.
nonisolated enum ProcessTable {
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

    private static func info(_ pid: Int32) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info
    }
}
