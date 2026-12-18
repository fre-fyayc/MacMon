import Darwin

/// The Mac's network traffic in and out, in bytes per second (S-021), from
/// the interface counters (`getifaddrs`, `if_data`). Only physical
/// interfaces (Ethernet type: Wi-Fi, Ethernet, AirDrop), so loopback and VPN
/// tunnels don't count the same bytes twice. Per app needs a private API,
/// so MacMon shows only the total.
public final class NetworkSampler {
    private var last: [String: (in: UInt32, out: UInt32)] = [:]
    private var lastTime: UInt64 = 0

    public init() {}

    /// Bytes per second since the last call; nil on the first call.
    public func rates() -> (in: Double, out: Double)? {
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let counters = Self.counters()
        defer { last = counters; lastTime = now }
        guard lastTime > 0, now > lastTime else { return nil }
        var inBytes: UInt64 = 0, outBytes: UInt64 = 0
        for (name, c) in counters {
            guard let before = last[name] else { continue }
            inBytes += UInt64(Self.delta(before.in, c.in))
            outBytes += UInt64(Self.delta(before.out, c.out))
        }
        let seconds = Double(now - lastTime) / 1_000_000_000
        return (Double(inBytes) / seconds, Double(outBytes) / seconds)
    }

    /// `if_data` byte counters are 32-bit and wrap at 4 GB: wrapping math.
    static func delta(_ before: UInt32, _ now: UInt32) -> UInt32 { now &- before }

    static func counters() -> [String: (in: UInt32, out: UInt32)] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [:] }
        defer { freeifaddrs(first) }
        var result: [String: (in: UInt32, out: UInt32)] = [:]
        var cursor = first
        while let entry = cursor?.pointee {
            defer { cursor = entry.ifa_next }
            guard let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  entry.ifa_flags & UInt32(IFF_UP) != 0,
                  let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self).pointee,
                  data.ifi_type == UInt8(IFT_ETHER) else { continue }
            result[String(cString: entry.ifa_name)] = (data.ifi_ibytes, data.ifi_obytes)
        }
        return result
    }
}
