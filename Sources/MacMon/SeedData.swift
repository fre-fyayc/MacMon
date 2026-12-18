import Foundation
import MacMonKit

/// Sample apps for snapshots: APP_SEED=1 shows these instead of live data,
/// so every snapshot looks the same. They go through the real grouping code.
/// CPU, memory, and GPU.
@MainActor
enum SeedData {
    static var requested: Bool { ProcessInfo.processInfo.environment["APP_SEED"] == "1" }

    static let gb: UInt64 = 1_073_741_824
    static let mb: UInt64 = 1_048_576

    static var samples: [ProcessSample] {
        func p(_ pid: Int32, _ path: String, cpu: Double?, mem: UInt64, parent: Int32 = 1, responsible: Int32? = nil,
               gpu: Double? = nil) -> ProcessSample {
            ProcessSample(pid: pid, parentPID: parent, responsiblePID: responsible ?? pid,
                          name: String(path.split(separator: "/").last ?? ""), path: path,
                          cpuPercent: cpu, memory: mem, gpuPercent: gpu)
        }
        let webContent = "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent"
        return [
            p(501, "/Applications/Safari.app/Contents/MacOS/Safari", cpu: 3.2, mem: 420 * mb),
            p(502, webContent, cpu: 9.8, mem: 1 * gb + 200 * mb, responsible: 501, gpu: 6.2),
            p(503, webContent, cpu: 1.1, mem: 380 * mb, responsible: 501),
            p(510, "/Applications/Xcode.app/Contents/MacOS/Xcode", cpu: 6.4, mem: 2 * gb + 300 * mb, gpu: 1.4),
            p(511, "/usr/bin/swift-frontend", cpu: 22.5, mem: 900 * mb, parent: 510),
            p(512, "/Applications/Xcode.app/Contents/Developer/usr/bin/sourcekit-lsp", cpu: 1.8, mem: 640 * mb),
            p(520, "/System/Applications/Music.app/Contents/MacOS/Music", cpu: 2.1, mem: 310 * mb, gpu: 0.8),
            p(530, "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder", cpu: 0.3, mem: 190 * mb),
            p(540, "/System/Applications/Mail.app/Contents/MacOS/Mail", cpu: 0.4, mem: 520 * mb),
            p(550, "/System/Applications/Notes.app/Contents/MacOS/Notes", cpu: 0.1, mem: 140 * mb),
            p(560, "/System/Applications/Calendar.app/Contents/MacOS/Calendar", cpu: nil, mem: 96 * mb),
            p(570, "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal", cpu: 0.6, mem: 88 * mb),
            p(571, "/opt/homebrew/bin/node", cpu: 4.7, mem: 260 * mb, parent: 570, responsible: 570),
            p(100, "/usr/sbin/cfprefsd", cpu: 0.2, mem: 12 * mb),
            p(101, "/usr/libexec/trustd", cpu: 0.1, mem: 18 * mb),
            p(102, "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer", cpu: 7.9, mem: 1 * gb, gpu: 14.6),
        ]
    }

    /// 30 menu bar CPU readings: calm, a build, calm again.
    static let cpuHistory: [Double] = [12, 10, 14, 11, 9, 13, 18, 35, 62, 78, 85, 81, 74, 66, 58,
                                       44, 30, 22, 18, 15, 12, 16, 24, 20, 14, 11, 9, 12, 28, 61]

    /// Puts the list into the state a snapshot page shows.
    static func prepare(page: String) {
        let state = ListState.shared
        state.search = ""
        if let monitor {
            show(in: monitor, loading: page == "window-loading",
                 pressure: page == "window-pressure" ? .warning : .normal)
            // Not saved: seed runs never write settings (Monitor.frozen).
            monitor.showNetwork = page == "window-network"
        }
        switch page {
        case "window-expanded":
            // Safari open (web content under it), one of its processes selected.
            state.expanded = ["/Applications/Safari.app"]
            state.selection = RowID.process(502)
        case "window-search":
            // "node" matches a process inside Terminal: Terminal stays, opened.
            state.expanded = []
            state.selection = nil
            state.search = "node"
        case "window-noresults":
            state.expanded = []
            state.selection = nil
            state.search = "Photoshop"
        default:
            state.expanded = []
            state.selection = RowID.app("/Applications/Xcode.app")
        }
    }

    private static weak var monitor: Monitor?

    /// `loading`: before the second reading (S-019), every CPU is "–".
    static func show(in monitor: Monitor, loading: Bool = false, pressure: MemoryPressure = .normal) {
        self.monitor = monitor
        let seed = loading ? samples.map { var p = $0; p.cpuPercent = nil; p.gpuPercent = nil; return p } : samples
        monitor.show(seed: AppGrouping.group(seed),
                     totals: SystemTotals(cpuPercent: loading ? nil : 61.2, memoryUsed: 14 * gb + 200 * mb,
                                          memoryTotal: 32 * gb, pressure: pressure,
                                          gpuPercent: loading ? nil : 23.0,
                                          networkIn: loading ? nil : 1_240_000, networkOut: loading ? nil : 86_000))
    }
}
