import Darwin
import Foundation
import IOKit

/// GPU use from the I/O Registry, with no admin rights (S-020, S-022).
///
/// - The whole GPU: the accelerator's "Device Utilization %"
///   (PerformanceStatistics), one property read.
/// - Per process: every GPU client under the accelerator names its process
///   ("IOUserClientCreator" = "pid 409, WindowServer") and lists
///   "AppUsage" entries with "accumulatedGPUTime" in nanoseconds. A delta
///   over wall time is the share of the GPU. About 1.5 ms for ~90 clients,
///   so it runs only while the window or the panel shows it.
public final class GPUSampler {
    private let accelerator: io_registry_entry_t
    private var lastTimes: [Int32: UInt64] = [:]
    private var lastWall: UInt64 = 0

    public init() {
        accelerator = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
    }

    deinit {
        if accelerator != 0 { IOObjectRelease(accelerator) }
    }

    /// 0–100, or nil when this Mac doesn't report it.
    public func utilization() -> Double? {
        guard accelerator != 0,
              let stats = IORegistryEntryCreateCFProperty(accelerator, "PerformanceStatistics" as CFString,
                                                          kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
              let value = stats["Device Utilization %"] as? NSNumber else { return nil }
        return min(100, max(0, value.doubleValue))
    }

    /// GPU % per pid since the last call. Empty on the first call, and for
    /// processes seen for the first time; those get no entry.
    public func perProcess() -> [Int32: Double] {
        let times = gpuTimes()
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        defer { lastTimes = times; lastWall = now }
        guard lastWall > 0, now > lastWall else { return [:] }
        let wall = Double(now - lastWall)
        var result: [Int32: Double] = [:]
        result.reserveCapacity(times.count)
        for (pid, time) in times {
            guard let before = lastTimes[pid] else { continue }
            // A closed GPU client takes its time with it: never below zero.
            let delta = time > before ? Double(time - before) : 0
            result[pid] = min(100, delta / wall * 100)
        }
        return result
    }

    /// Accumulated GPU nanoseconds per pid, summed over its GPU clients.
    func gpuTimes() -> [Int32: UInt64] {
        guard accelerator != 0 else { return [:] }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(accelerator, kIOServicePlane, &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }
        var times: [Int32: UInt64] = [:]
        while case let client = IOIteratorNext(iterator), client != 0 {
            defer { IOObjectRelease(client) }
            guard let creator = IORegistryEntryCreateCFProperty(client, "IOUserClientCreator" as CFString,
                                                                kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
                  let pid = Self.pid(fromCreator: creator),
                  let usage = IORegistryEntryCreateCFProperty(client, "AppUsage" as CFString,
                                                              kCFAllocatorDefault, 0)?.takeRetainedValue() as? [[String: Any]]
            else { continue }
            var sum: UInt64 = 0
            for entry in usage {
                sum &+= (entry["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0
            }
            times[pid, default: 0] &+= sum
        }
        return times
    }

    /// "pid 409, WindowServer" -> 409.
    static func pid(fromCreator creator: String) -> Int32? {
        guard creator.hasPrefix("pid ") else { return nil }
        return Int32(creator.dropFirst(4).prefix { $0.isNumber })
    }
}
