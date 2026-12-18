/// How hard an app (or the Mac) is working. The list stays calm: only
/// `.high` and `.critical` get a color of their own (S-017).
public enum LoadLevel: Int, Sendable, Comparable {
    case normal, high, critical

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// CPU is a share of the whole Mac (0–100). One busy core on a 10-core
    /// Mac is 10 %, so the limits sit well below 100.
    public static let cpuHigh = 25.0
    public static let cpuCritical = 50.0
    /// Memory as a share of installed memory.
    public static let memoryHigh = 0.10
    public static let memoryCritical = 0.20

    public static func cpu(_ percent: Double?) -> LoadLevel {
        guard let percent else { return .normal }
        return percent >= cpuCritical ? .critical : percent >= cpuHigh ? .high : .normal
    }

    /// The whole Mac: busy is normal; only near the top is it worth a color.
    public static let totalCPUHigh = 70.0
    public static let totalCPUCritical = 90.0

    public static func totalCPU(_ percent: Double?) -> LoadLevel {
        guard let percent else { return .normal }
        return percent >= totalCPUCritical ? .critical : percent >= totalCPUHigh ? .high : .normal
    }

    public static func memory(_ bytes: UInt64, of total: UInt64) -> LoadLevel {
        guard total > 0 else { return .normal }
        let share = Double(bytes) / Double(total)
        return share >= memoryCritical ? .critical : share >= memoryHigh ? .high : .normal
    }

    public init(_ pressure: MemoryPressure) {
        switch pressure {
        case .normal: self = .normal
        case .warning: self = .high
        case .critical: self = .critical
        }
    }
}
