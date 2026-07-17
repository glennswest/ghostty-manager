import Foundation
import Darwin

struct ProcInfo {
    let pid: Int32
    let ppid: Int32
    let name: String
}

/// Native process inspection via libproc — no shelling out.
enum ProcessInspector {
    private static let shellNames: Set<String> = ["zsh", "bash", "fish", "sh", "nu", "tcsh"]

    /// Enumerate all processes via sysctl KERN_PROC_ALL (the same source ps
    /// uses). libproc's proc_pidinfo can't read other users' processes, and
    /// Ghostty's shells are spawned through root-owned /usr/bin/login — those
    /// hops must be visible for ancestry walks to work.
    static func allProcesses() -> [ProcInfo] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        size += size / 8 // headroom for processes spawned between the two calls
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 4, &buffer, &size, nil, 0) == 0 else { return [] }

        let stride = MemoryLayout<kinfo_proc>.stride
        let count = size / stride
        var result: [ProcInfo] = []
        result.reserveCapacity(count)
        buffer.withUnsafeBytes { raw in
            let procs = raw.baseAddress!.assumingMemoryBound(to: kinfo_proc.self)
            for i in 0..<count {
                var kp = procs[i]
                guard kp.kp_proc.p_pid > 0 else { continue }
                let name = withUnsafePointer(to: &kp.kp_proc.p_comm) {
                    $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN) + 1) { String(cString: $0) }
                }
                result.append(ProcInfo(pid: kp.kp_proc.p_pid, ppid: kp.kp_eproc.e_ppid, name: name))
            }
        }
        return result
    }

    static func executablePath(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    /// The claude CLI's versioned binary is literally named after its version
    /// (e.g. ~/.local/share/claude/versions/2.1.212), so pbi_comm reads
    /// "2.1.212" — identify claude by its executable path instead.
    static func isClaude(_ proc: ProcInfo) -> Bool {
        if normalized(proc.name).hasPrefix("claude") { return true }
        guard let path = executablePath(of: proc.pid) else { return false }
        // Exact path-component match so e.g. /tmp/claude-501/… doesn't count.
        return path.split(separator: "/").contains { $0 == "claude" || $0 == ".claude" }
    }

    static func cwd(of pid: Int32) -> String? {
        var vpi = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vpi, size) == size else { return nil }
        return withUnsafePointer(to: &vpi.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
    }

    static func ghosttyPid() -> Int32? {
        allProcesses().first { normalized($0.name) == "ghostty" }?.pid
    }

    /// pbi_comm can carry a login-shell "-" prefix or a path; reduce to a bare
    /// executable name for matching.
    private static func normalized(_ name: String) -> String {
        var n = name
        if n.hasPrefix("-") { n.removeFirst() }
        if let slash = n.lastIndex(of: "/") { n = String(n[n.index(after: slash)...]) }
        return n
    }

    /// Directories in which a `claude` process is currently running inside a
    /// Ghostty shell. Ghostty spawns shells through `/usr/bin/login`
    /// (ghostty → login → zsh → claude), so ancestry is walked to any depth
    /// rather than requiring direct parentage. Both the shell's cwd and the
    /// claude process's own cwd are included, so a `cd` after launching claude
    /// doesn't lose the association.
    static func claudeDirs() -> Set<String> {
        let procs = allProcesses()
        let ghosttyPids = Set(procs.filter { normalized($0.name) == "ghostty" }.map(\.pid))
        guard !ghosttyPids.isEmpty else { return [] }

        var byPid: [Int32: ProcInfo] = [:]
        var children: [Int32: [ProcInfo]] = [:]
        for p in procs {
            byPid[p.pid] = p
            children[p.ppid, default: []].append(p)
        }

        // A window's shell is either a direct child of ghostty or one hop away
        // through /usr/bin/login. Deeper shells (e.g. subshells claude itself
        // spawns) are not terminal sessions and must not qualify.
        let shells = procs.filter { p in
            guard shellNames.contains(normalized(p.name)) else { return false }
            if ghosttyPids.contains(p.ppid) { return true }
            if let parent = byPid[p.ppid], ghosttyPids.contains(parent.ppid) { return true }
            return false
        }

        var dirs: Set<String> = []
        for shell in shells {
            var queue = children[shell.pid] ?? []
            var claudeProc: ProcInfo?
            while let p = queue.popLast() {
                if isClaude(p) { claudeProc = p; break }
                queue.append(contentsOf: children[p.pid] ?? [])
            }
            guard let claudeProc else { continue }
            if let d = cwd(of: shell.pid) { dirs.insert(d) }
            if let d = cwd(of: claudeProc.pid) { dirs.insert(d) }
        }
        return dirs
    }
}
