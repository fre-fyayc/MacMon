import Darwin

public enum MemoryPressure: Int, Sendable {
    case normal = 1, warning = 2, critical = 4
}

/// The whole Mac's CPU and memory, shown above the list and in the menu bar.
public struct SystemTotals: Sendable, Equatable {
    /// 0–100; `nil` on the first call.
    public var cpuPercent: Double?
    public var memoryUsed: UInt64
    public var memoryTotal: UInt64
    public var pressure: MemoryPressure

    public init(cpuPercent: Double?, memoryUsed: UInt64, memoryTotal: UInt64, pressure: MemoryPressure) {
        self.cpuPercent = cpuPercent
        self.memoryUsed = memoryUsed
        self.memoryTotal = memoryTotal
        self.pressure = pressure
    }
}

/// Reads whole-Mac totals with one or two Mach calls. Cheap enough to run
/// every tick while MacMon sits in the menu bar.
public final class SystemSampler {
    private let host = mach_host_self()
    private var lastBusy: UInt64 = 0
    private var lastTotal: UInt64 = 0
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
        let t = load.cpu_ticks
        let user = UInt64(t.0), system = UInt64(t.1), idle = UInt64(t.2), nice = UInt64(t.3)
        let busy = user + system + nice
        let total = busy + idle
        defer { lastBusy = busy; lastTotal = total }
        guard lastTotal > 0, total > lastTotal else { return nil }
        return Double(busy - lastBusy) / Double(total - lastTotal) * 100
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
