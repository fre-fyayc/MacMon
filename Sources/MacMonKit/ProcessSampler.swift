import Darwin

/// One process at one tick.
public struct ProcessSample: Sendable, Equatable, Identifiable {
    public var pid: Int32
    public var parentPID: Int32
    /// The process macOS holds responsible for this one (Safari for its web
    /// content processes). Equals `pid` when nothing else is responsible.
    public var responsiblePID: Int32
    public var name: String
    /// Full path of the executable; empty when macOS does not tell us.
    public var path: String
    /// Share of the whole Mac's CPU, 0–100. `nil` on the first tick a
    /// process is seen, because there is no earlier CPU time to compare with.
    public var cpuPercent: Double?
    /// Share of the GPU's time, 0–100 (S-022). Set by the app from
    /// `GPUSampler`; `nil` for processes that never used the GPU.
    public var gpuPercent: Double?
    /// Memory footprint in bytes, the number Activity Monitor calls "Memory".
    public var memory: UInt64
    /// The outermost `.app` that contains `path`, worked out once per process.
    public var appBundle: String?

    public var id: Int32 { pid }

    public init(pid: Int32, parentPID: Int32, responsiblePID: Int32, name: String,
                path: String, cpuPercent: Double?, memory: UInt64, appBundle: String?? = nil,
                gpuPercent: Double? = nil) {
        self.gpuPercent = gpuPercent
        self.appBundle = appBundle ?? AppGrouping.bundlePath(for: path)
        self.pid = pid
        self.parentPID = parentPID
        self.responsiblePID = responsiblePID
        self.name = name
        self.path = path
        self.cpuPercent = cpuPercent
        self.memory = memory
    }
}

/// Reads CPU time and memory for every process with libproc.
///
/// Cost per tick: one `proc_listallpids` call plus one `proc_pid_rusage` call
/// per process. Name, path and parent are read once, when a pid first shows
/// up (or is reused by a new process), and cached. Buffers are kept between
/// ticks, so a steady system allocates almost nothing.
public final class ProcessSampler {
    private struct Entry {
        var startTime: UInt64
        var cpuNanos: UInt64
        var parentPID: Int32
        var responsiblePID: Int32
        var name: String
        var path: String
        var appBundle: String?
        var seenAt: UInt64
    }

    public let coreCount: Int
    /// Processes that could not be read on the last tick (usually exited mid-tick
    /// or not readable by this user).
    public private(set) var unreadableCount = 0

    private var entries: [Int32: Entry] = [:]
    private var pids: [pid_t] = []
    private var dead: [Int32] = []
    /// Pids this user may not read (root and other users' processes). Asking
    /// again every tick costs a failed system call each; they are retried
    /// every `retryUnreadableEvery` ticks, in case a pid is reused.
    private var unreadable = Set<Int32>()
    private let retryUnreadableEvery: UInt64 = 30
    private var samples: [ProcessSample] = []
    private var pathBuffer = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
    private var lastWallNanos: UInt64 = 0
    private var tick: UInt64 = 0
    private let timebaseNumer: UInt64
    private let timebaseDenom: UInt64

    public init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        timebaseNumer = UInt64(info.numer)
        timebaseDenom = UInt64(max(info.denom, 1))
        coreCount = max(1, sysconf(Int32(_SC_NPROCESSORS_ONLN)))
    }

    /// Takes one sample of every process. The returned array is reused on the
    /// next call; copy what you keep.
    public func sample() -> [ProcessSample] {
        tick &+= 1
        let now = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
        let wall = lastWallNanos == 0 ? 0 : now &- lastWallNanos
        lastWallNanos = now

        let count = listPIDs()
        samples.removeAll(keepingCapacity: true)
        if tick % retryUnreadableEvery == 0 { unreadable.removeAll(keepingCapacity: true) }

        for i in 0..<count {
            let pid = pids[i]
            if unreadable.contains(pid) { continue }
            guard let usage = rusage(of: pid) else {
                unreadable.insert(pid)
                continue
            }
            // Mach time units (ticks on Apple silicon) to nanoseconds.
            let cpu = (usage.ri_user_time &+ usage.ri_system_time) &* timebaseNumer / timebaseDenom
            let start = usage.ri_proc_start_abstime

            var percent: Double?
            if var entry = entries[pid], entry.startTime == start {
                if wall > 0, cpu >= entry.cpuNanos {
                    percent = Double(cpu - entry.cpuNanos) / Double(wall) / Double(coreCount) * 100
                }
                entry.cpuNanos = cpu
                entry.seenAt = tick
                entries[pid] = entry
            } else {
                entries[pid] = makeEntry(pid: pid, start: start, cpu: cpu)
            }
            let entry = entries[pid]!
            samples.append(ProcessSample(
                pid: pid, parentPID: entry.parentPID, responsiblePID: entry.responsiblePID,
                name: entry.name, path: entry.path,
                cpuPercent: percent.map { min(100, $0) }, memory: usage.ri_phys_footprint,
                appBundle: .some(entry.appBundle)))
        }
        unreadableCount = unreadable.count

        // Forget processes that are gone.
        dead.removeAll(keepingCapacity: true)
        for (pid, entry) in entries where entry.seenAt != tick { dead.append(pid) }
        for pid in dead { entries.removeValue(forKey: pid) }

        return samples
    }

    // MARK: - libproc

    private func listPIDs() -> Int {
        let needed = Int(proc_listallpids(nil, 0))
        if pids.count < needed + 64 { pids = [pid_t](repeating: 0, count: needed + 256) }
        let bytes = Int32(pids.count * MemoryLayout<pid_t>.size)
        let n = pids.withUnsafeMutableBufferPointer { proc_listallpids($0.baseAddress, bytes) }
        return max(0, min(Int(n), pids.count))
    }

    private func rusage(of pid: pid_t) -> rusage_info_v4? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info : nil
    }

    private func makeEntry(pid: pid_t, start: UInt64, cpu: UInt64) -> Entry {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        let got = proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size

        let path: String = pathBuffer.withUnsafeMutableBufferPointer { buf in
            let n = proc_pidpath(pid, buf.baseAddress, UInt32(buf.count))
            return n > 0 ? String(cString: buf.baseAddress!) : ""
        }
        var name = path.isEmpty ? "" : String(path[path.index(after: path.lastIndex(of: "/") ?? path.startIndex)...])
        if name.isEmpty, got {
            name = withUnsafeBytes(of: info.pbsi_comm) { raw in
                String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
        }
        if name.isEmpty { name = pid == 0 ? "kernel_task" : "Process \(pid)" }

        return Entry(startTime: start, cpuNanos: cpu,
                     parentPID: got ? Int32(info.pbsi_ppid) : 0,
                     responsiblePID: Responsibility.responsiblePID(for: pid),
                     name: name, path: path, appBundle: AppGrouping.bundlePath(for: path), seenAt: tick)
    }
}

/// Which process macOS holds responsible for another. This is how Activity
/// Monitor ties XPC services and helpers to their app. The function is not
/// in a public header, so it is looked up at run time; without it every
/// process is its own responsible process and grouping falls back to paths.
enum Responsibility {
    private typealias Fn = @convention(c) (pid_t) -> pid_t
    private static let fn: Fn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(sym, to: Fn.self)
    }()

    static func responsiblePID(for pid: pid_t) -> pid_t {
        guard let fn else { return pid }
        let r = fn(pid)
        return r > 0 ? r : pid
    }
}
