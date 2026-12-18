import AppKit
import MacMonKit

/// Live CPU and memory for the window and the menu bar.
///
/// Two independent timers (S-006, S-007):
/// - The menu bar timer runs always, every 5 s: whole-Mac CPU and memory,
///   two cheap Mach calls. Every change of the menu bar costs macOS a redraw,
///   so it changes at most every 5 s.
/// - The window timer runs only while the window is on screen, at the
///   refresh interval from Settings: every process, grouped by app.
@Observable
final class Monitor {
    static let menuBarInterval: Double = 5

    private(set) var apps: [AppGroup] = []
    private(set) var totals = SystemTotals(cpuPercent: nil, memoryUsed: 0, memoryTotal: 0, pressure: .normal)
    /// Ticks that sampled every process; the self-test reads it.
    @ObservationIgnored private(set) var processTicks = 0

    var sortKey: SortKey = SortKey(rawValue: UserDefaults.standard.string(forKey: "sortKey") ?? "") ?? .cpu {
        didSet {
            // Only act on a real change.
            guard sortKey != oldValue else { return }
            UserDefaults.standard.set(sortKey.rawValue, forKey: "sortKey")
            apps = AppGrouping.sorted(apps, by: sortKey)
        }
    }

    /// S-014: how the menu bar panel sorts its top apps; separate from the window.
    var panelSortKey: SortKey = SortKey(rawValue: UserDefaults.standard.string(forKey: "panelSortKey") ?? "") ?? .cpu {
        didSet { UserDefaults.standard.set(panelSortKey.rawValue, forKey: "panelSortKey") }
    }

    /// S-016: how many top apps the menu bar panel lists.
    static let panelCounts = [3, 5, 10]
    var panelCount: Int = Monitor.panelCounts.contains(UserDefaults.standard.integer(forKey: "panelCount"))
        ? UserDefaults.standard.integer(forKey: "panelCount") : 5 {
        didSet { UserDefaults.standard.set(panelCount, forKey: "panelCount") }
    }

    /// S-021: whether the header shows network in and out. Off by default.
    /// Seed and snapshot runs change it without saving.
    var showNetwork: Bool = UserDefaults.standard.bool(forKey: "showNetwork") {
        didSet { if !frozen { UserDefaults.standard.set(showNetwork, forKey: "showNetwork") } }
    }

    /// S-012: whether the System row is in the list. Totals count it either way.
    var showSystem: Bool = UserDefaults.standard.object(forKey: "showSystem") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showSystem, forKey: "showSystem") }
    }

    var interval: Double = Monitor.savedInterval {
        didSet {
            guard interval != oldValue else { return }
            UserDefaults.standard.set(interval, forKey: "interval")
            if detailTimer != nil { startDetailTimer() }
        }
    }

    /// Is the main window on screen (not closed, minimized, or covered)?
    var windowVisible = false {
        didSet { if windowVisible != oldValue { detailChanged() } }
    }

    /// Is the menu bar panel open (S-013)? It shows the top apps, so it
    /// needs per-process samples too.
    var panelOpen = false {
        didSet { if panelOpen != oldValue { detailChanged() } }
    }

    /// Per-process sampling runs only while someone can see it.
    var detailWanted: Bool { windowVisible || panelOpen }

    private func detailChanged() {
        guard !frozen else { return }
        if detailWanted {
            guard detailTimer == nil else { return }
            resumeDetail()
            startDetailTimer()
        } else {
            detailTimer?.invalidate()
            detailTimer = nil
        }
    }

    @ObservationIgnored private let processes = ProcessSampler()
    /// GPU use (S-020, S-022), read only with the per-process samples.
    @ObservationIgnored private let gpu = GPUSampler()
    /// Network totals (S-021), read with the per-process samples.
    @ObservationIgnored private let network = NetworkSampler()
    /// For the window: CPU since the last window tick.
    @ObservationIgnored private let system = SystemSampler()
    /// For the menu bar: CPU averaged over the last 5 s.
    @ObservationIgnored private let menuBarSystem = SystemSampler()
    @ObservationIgnored private var detailTimer: Timer?
    @ObservationIgnored private var menuBarTimer: Timer?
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
        _ = menuBarSystem.cpuPercent()
        // A first menu bar value soon, then every 5 s.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            menuBarTick()
        }
        menuBarTimer = makeTimer(Self.menuBarInterval) { [weak self] in self?.menuBarTick() }
        if detailWanted { startDetailTimer() }
    }

    /// Fixed data for snapshots: no timers, no sampling.
    func show(seed apps: [AppGroup], totals: SystemTotals) {
        frozen = true
        detailTimer?.invalidate()
        menuBarTimer?.invalidate()
        self.apps = AppGrouping.sorted(apps, by: sortKey)
        self.totals = totals
        StatusItemController.shared.show(cpu: totals.cpuPercent, memory: totals.memoryFraction)
    }

    private func startDetailTimer() {
        guard !frozen else { return }
        detailTimer?.invalidate()
        detailTimer = makeTimer(interval) { [weak self] in self?.tick() }
    }

    private func makeTimer(_ seconds: Double, _ action: @escaping @MainActor () -> Void) -> Timer {
        let t = Timer(timeInterval: seconds, repeats: true) { _ in
            MainActor.assumeIsolated { action() }
        }
        // Let macOS bundle MacMon's wakeups with others.
        t.tolerance = seconds * 0.2
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    /// One detail tick: every process, grouped by app.
    func tick() {
        guard !frozen, detailWanted else { return }
        sampleEverything()
    }

    /// One menu bar tick. Never writes `totals`: that would make SwiftUI
    /// update a hidden window.
    func menuBarTick() {
        guard !frozen else { return }
        let used = menuBarSystem.memoryUsed()
        let total = menuBarSystem.memoryTotal
        StatusItemController.shared.show(cpu: menuBarSystem.cpuPercent(),
                                          memory: total == 0 ? nil : Double(used) / Double(total))
    }

    /// Coming back from hidden: the last per-process CPU times are old, so
    /// prime the sampler now and show numbers half a second later.
    private func resumeDetail() {
        let primed = processes.sample()
        _ = gpu.perProcess()
        _ = network.rates()
        var totals = system.sample()
        totals.gpuPercent = gpu.utilization()
        // S-019: on first open, show the apps at once with their memory and
        // "–" for CPU, instead of a spinner. CPU needs a second reading.
        if apps.isEmpty {
            apps = AppGrouping.group(primed.map { var p = $0; p.cpuPercent = nil; return p }, sortedBy: .memory)
            totals.cpuPercent = nil
            self.totals = totals
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            if detailWanted { sampleEverything() }
        }
    }

    private func sampleEverything() {
        processTicks += 1
        var samples = processes.sample()
        // S-022: each process's share of the GPU since the last tick.
        let gpuShares = gpu.perProcess()
        if !gpuShares.isEmpty {
            for i in samples.indices { samples[i].gpuPercent = gpuShares[samples[i].pid] }
        }
        var groups = AppGrouping.group(samples, sortedBy: sortKey)
        var now = system.sample()
        now.gpuPercent = gpu.utilization()
        if let rates = network.rates() {
            now.networkIn = rates.in
            now.networkOut = rates.out
        }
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

extension SystemTotals {
    var memoryFraction: Double? {
        memoryTotal == 0 ? nil : Double(memoryUsed) / Double(memoryTotal)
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

    /// Network speed in decimal units, like the Finder and Network Utility: "85 KB/s", "1,2 MB/s".
    static func rate(_ bytesPerSecond: Double?) -> String {
        guard let b = bytesPerSecond else { return "–" }
        if b >= 1_000_000 { return (b / 1_000_000).formatted(.number.precision(.fractionLength(1))) + " MB/s" }
        return (b / 1_000).formatted(.number.precision(.fractionLength(0))) + " KB/s"
    }

    static func gigabytes(_ bytes: UInt64, digits: Int = 1) -> String {
        (Double(bytes) / 1_073_741_824).formatted(.number.precision(.fractionLength(digits)))
    }
}
