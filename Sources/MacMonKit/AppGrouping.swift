import Foundation

/// Every process that belongs to one app, counted together. The row in the list.
public struct AppGroup: Sendable, Equatable, Identifiable {
    /// The app bundle path, or `AppGroup.systemID` for processes without an app.
    public var id: String
    public var name: String
    /// `nil` for the System group.
    public var bundlePath: String?
    /// Sum of the processes' CPU, 0–100; `nil` until at least one process has a value.
    public var cpuPercent: Double?
    public var memory: UInt64
    /// Sum of the processes' GPU, 0–100; `nil` when none used the GPU (S-022).
    public var gpuPercent: Double?
    public var processes: [ProcessSample]

    public static let systemID = "system"
    public var isSystem: Bool { id == Self.systemID }
}

/// A metric MacMon measures for each app and process, in column order.
/// The list sorts by one of them, so it is also the sort key.
public enum SortKey: String, Sendable, CaseIterable {
    case cpu, memory, gpu

    /// CPU and GPU in percent (0–100), memory in bytes; nil when not measured.
    public func value(of app: AppGroup) -> Double? {
        switch self {
        case .cpu: app.cpuPercent
        case .memory: Double(app.memory)
        case .gpu: app.gpuPercent
        }
    }

    public func value(of process: ProcessSample) -> Double? {
        switch self {
        case .cpu: process.cpuPercent
        case .memory: Double(process.memory)
        case .gpu: process.gpuPercent
        }
    }

    /// How full the value's bar is, 0–1. Memory is a share of installed memory.
    public func fraction(_ value: Double?, memoryTotal: UInt64) -> Double {
        guard let value else { return 0 }
        switch self {
        case .cpu, .gpu: return value / 100
        case .memory: return memoryTotal == 0 ? 0 : value / Double(memoryTotal)
        }
    }

    /// An app's load for this metric (S-017). System never gets a CPU or
    /// memory color: its CPU includes an estimate.
    public func load(of app: AppGroup, memoryTotal: UInt64) -> LoadLevel {
        switch self {
        case .cpu: app.isSystem ? .normal : LoadLevel.cpu(app.cpuPercent)
        case .memory: app.isSystem ? .normal : LoadLevel.memory(app.memory, of: memoryTotal)
        case .gpu: LoadLevel.cpu(app.gpuPercent)
        }
    }
}

public enum AppGrouping {
    /// The outermost `.app` bundle that contains `path`, so a helper inside
    /// `Google Chrome.app/Contents/Frameworks/…/Helper.app` belongs to Google Chrome.
    public static func bundlePath(for path: String) -> String? {
        guard let range = path.range(of: ".app/") else {
            return path.hasSuffix(".app") ? path : nil
        }
        return String(path[..<range.lowerBound]) + ".app"
    }

    /// The display name of a bundle path: its last component without `.app`.
    public static func name(forBundle path: String) -> String {
        let last = path.split(separator: "/").last.map(String.init) ?? path
        return last.hasSuffix(".app") ? String(last.dropLast(4)) : last
    }

    /// Groups processes by app. Order of lookup for each process: its own app,
    /// the responsible process's app (Safari for its web content), then the
    /// first parent with an app (Terminal for a shell command).
    /// Processes with none of those go to the System group.
    public static func group(_ samples: [ProcessSample], sortedBy key: SortKey = .cpu) -> [AppGroup] {
        var byPID: [Int32: Int] = [:]
        byPID.reserveCapacity(samples.count)
        for (i, s) in samples.enumerated() { byPID[s.pid] = i }

        func bundle(ofPID pid: Int32) -> String? {
            guard let i = byPID[pid] else { return nil }
            return samples[i].appBundle
        }

        func owner(of s: ProcessSample) -> String? {
            if let b = s.appBundle { return b }
            if s.responsiblePID != s.pid, let b = bundle(ofPID: s.responsiblePID) { return b }
            var ppid = s.parentPID
            var steps = 0
            while ppid > 1, steps < 32, let i = byPID[ppid] {
                if let b = samples[i].appBundle { return b }
                ppid = samples[i].parentPID
                steps += 1
            }
            return nil
        }

        var groups: [String: AppGroup] = [:]
        for s in samples {
            let bundle = owner(of: s)
            let id = bundle ?? AppGroup.systemID
            var g = groups[id] ?? AppGroup(
                id: id, name: bundle.map(name(forBundle:)) ?? "System",
                bundlePath: bundle, cpuPercent: nil, memory: 0, gpuPercent: nil, processes: [])
            if let c = s.cpuPercent { g.cpuPercent = (g.cpuPercent ?? 0) + c }
            if let gpu = s.gpuPercent { g.gpuPercent = min(100, (g.gpuPercent ?? 0) + gpu) }
            g.memory &+= s.memory
            g.processes.append(s)
            groups[id] = g
        }

        return sorted(Array(groups.values), by: key)
    }

    /// Apps and the processes inside each, highest first by `key`.
    public static func sorted(_ groups: [AppGroup], by key: SortKey) -> [AppGroup] {
        var result = groups
        for i in result.indices { result[i].processes.sort(by: order(key)) }
        result.sort(by: order(key))
        return result
    }

    /// Highest first; ties broken by name so rows don't swap places between ticks.
    static func order(_ key: SortKey) -> (AppGroup, AppGroup) -> Bool {
        { a, b in
            let x = key.value(of: a) ?? -1, y = key.value(of: b) ?? -1
            return x != y ? x > y : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    static func order(_ key: SortKey) -> (ProcessSample, ProcessSample) -> Bool {
        { a, b in
            let x = key.value(of: a) ?? -1, y = key.value(of: b) ?? -1
            return x != y ? x > y : a.pid < b.pid
        }
    }
}
