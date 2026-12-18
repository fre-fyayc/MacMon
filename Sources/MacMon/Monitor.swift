import AppKit
import MacMonKit

/// Live CPU and memory for the window and the menu bar.
///
/// Two speeds (S-007): while the window is visible, every tick samples every
/// process and groups them by app. While it is hidden, a tick reads only the
/// Mac's total CPU for the menu bar label: one Mach call.
@Observable
final class Monitor {
    private(set) var apps: [AppGroup] = []
    private(set) var totals = SystemTotals(cpuPercent: nil, memoryUsed: 0, memoryTotal: 0, pressure: .normal) {
        didSet { StatusItemController.shared.show(cpu: totals.cpuPercent) }
    }
    /// Ticks that sampled every process; the self-test reads it.
    @ObservationIgnored private(set) var processTicks = 0

    var sortKey: SortKey = SortKey(rawValue: UserDefaults.standard.string(forKey: "sortKey") ?? "") ?? .cpu {
        didSet {
            // The table writes the sort back while it updates; only act on a real change.
            guard sortKey != oldValue else { return }
            UserDefaults.standard.set(sortKey.rawValue, forKey: "sortKey")
            apps = AppGrouping.sorted(apps, by: sortKey)
        }
    }

    var interval: Double = Monitor.savedInterval {
        didSet {
            guard interval != oldValue else { return }
            UserDefaults.standard.set(interval, forKey: "interval")
            schedule()
        }
    }

    /// Is the main window on screen (not closed, minimized, or covered)?
    var windowVisible = false {
        didSet {
            guard windowVisible != oldValue, !frozen else { return }
            if windowVisible { resumeDetail() }
        }
    }

    @ObservationIgnored private let processes = ProcessSampler()
    @ObservationIgnored private let system = SystemSampler()
    @ObservationIgnored private var timer: Timer?
    /// Snapshot and seed runs show fixed data and never sample.
    @ObservationIgnored private var frozen = false

    static var savedInterval: Double {
        let v = UserDefaults.standard.double(forKey: "interval")
        return [1, 2, 5].contains(v) ? v : 2
    }

    init() {
        totals.memoryTotal = system.memoryTotal
    }

    func start() {
        _ = system.cpuPercent()
        tick()
        schedule()
    }

    /// Fixed data for snapshots: no timer, no sampling.
    func show(seed apps: [AppGroup], totals: SystemTotals) {
        frozen = true
        timer?.invalidate()
        self.apps = AppGrouping.sorted(apps, by: sortKey)
        self.totals = totals
    }

    private func schedule() {
        guard !frozen else { return }
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // Let macOS bundle MacMon's wakeups with others.
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func tick() {
        guard !frozen else { return }
        if windowVisible {
            sampleEverything()
        } else {
            // Only the menu bar. Writing `totals` here would make SwiftUI
            // update the hidden window on every tick.
            StatusItemController.shared.show(cpu: system.cpuPercent())
        }
    }

    /// Coming back from hidden: the last per-process CPU times are old, so
    /// prime the sampler now and show numbers half a second later.
    private func resumeDetail() {
        _ = processes.sample()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            sampleEverything()
        }
    }

    private func sampleEverything() {
        processTicks += 1
        let samples = processes.sample()
        var groups = AppGrouping.group(samples, sortedBy: sortKey)
        let now = system.sample()
        // Processes MacMon can't read still use CPU. Give what is left over to System.
        if let total = now.cpuPercent {
            let readable = groups.reduce(0) { $0 + ($1.cpuPercent ?? 0) }
            let rest = max(0, total - readable)
            if let i = groups.firstIndex(where: \.isSystem) {
                groups[i].cpuPercent = (groups[i].cpuPercent ?? 0) + rest
            }
            groups = AppGrouping.sorted(groups, by: sortKey)
        }
        apps = groups
        totals = now
    }
}


/// App icons and names, read once per bundle and kept.
@MainActor
enum AppInfo {
    private static var icons: [String: NSImage] = [:]
    private static var names: [String: String] = [:]

    static func icon(for app: AppGroup) -> NSImage? {
        guard let path = app.bundlePath else { return nil }
        if let icon = icons[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 32, height: 32)
        icons[path] = icon
        return icon
    }

    static func name(for app: AppGroup) -> String {
        guard let path = app.bundlePath else { return app.name }
        if let name = names[path] { return name }
        var name = FileManager.default.displayName(atPath: path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        names[path] = name
        return name
    }
}

enum Format {
    static func cpu(_ value: Double?) -> String {
        guard let value else { return "–" }
        return value.formatted(.number.precision(.fractionLength(1))) + " %"
    }

    static func memory(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824
        if gb >= 1 { return gb.formatted(.number.precision(.fractionLength(1))) + " GB" }
        let mb = Double(bytes) / 1_048_576
        return mb.formatted(.number.precision(.fractionLength(0))) + " MB"
    }

    static func gigabytes(_ bytes: UInt64, digits: Int = 1) -> String {
        (Double(bytes) / 1_073_741_824).formatted(.number.precision(.fractionLength(digits)))
    }
}
