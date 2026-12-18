import Darwin

public enum MemoryPressure: Int, Sendable {
    case normal = 1, warning = 2, critical = 4
}

/// The whole Mac's CPU, memory, and GPU, shown above the list and in the menu bar.
public struct SystemTotals: Sendable, Equatable {
    /// 0–100; `nil` on the first call.
    public var cpuPercent: Double?
    public var memoryUsed: UInt64
    public var memoryTotal: UInt64
    public var pressure: MemoryPressure
    /// 0–100; `nil` when the Mac doesn't report it (S-020). Set by the app from `GPUSampler`.
    public var gpuPercent: Double?
    /// Bytes per second over the physical interfaces (S-021); `nil` until measured.
    public var networkIn: Double?
    public var networkOut: Double?

    public init(cpuPercent: Double?, memoryUsed: UInt64, memoryTotal: UInt64, pressure: MemoryPressure,
                gpuPercent: Double? = nil, networkIn: Double? = nil, networkOut: Double? = nil) {
        self.cpuPercent = cpuPercent
        self.gpuPercent = gpuPercent
        self.networkIn = networkIn
        self.networkOut = networkOut
        self.memoryUsed = memoryUsed
        self.memoryTotal = memoryTotal
        self.pressure = pressure
    }
}

/// Reads whole-Mac totals with one or two Mach calls. Cheap enough to run
/// every tick while MacMon sits in the menu bar.
public final class SystemSampler {
    private let host = mach_host_self()
    private var lastBusy: UInt32 = 0
    private var lastTotal: UInt32 = 0
    private var primed = false
    private var lastPercent: Double?
    private let pageSize = UInt64(getpagesize())
    public let memoryTotal: UInt64

    public init() {
        var size: UInt64 = 0
        var len = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &size, &len, nil, 0)
        memoryTotal = size
    }

    /// Total CPU since the last call, 0–100. One Mach call.
    public func cpuPercent() -> Double? {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        // 32-bit counters: wrapping subtraction survives a wrap after weeks of uptime.
        let t = load.cpu_ticks
        let busy = t.0 &+ t.1 &+ t.3
        let total = busy &+ t.2
        let busyDelta = busy &- lastBusy, totalDelta = total &- lastTotal
        guard primed else {
            primed = true
            lastBusy = busy; lastTotal = total
            return nil
        }
        // The kernel adds ticks up in batches; for up to ~0.6 s nothing may
        // move. Keep the last reading instead of showing none.
        guard totalDelta > 0 else { return lastPercent }
        lastBusy = busy; lastTotal = total
        lastPercent = min(100, Double(busyDelta) / Double(totalDelta) * 100)
        return lastPercent
    }

    /// Memory used the way Activity Monitor counts it: app memory + wired + compressed.
    public func memoryUsed() -> UInt64 {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        let app = UInt64(vm.internal_page_count) &- UInt64(vm.purgeable_count)
        return (app + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)) * pageSize
    }

    public func pressure() -> MemoryPressure {
        var level: Int32 = 1
        var len = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &len, nil, 0)
        return MemoryPressure(rawValue: Int(level)) ?? .normal
    }

    public func sample() -> SystemTotals {
        SystemTotals(cpuPercent: cpuPercent(), memoryUsed: memoryUsed(),
                     memoryTotal: memoryTotal, pressure: pressure())
    }
}
