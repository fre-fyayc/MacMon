import AppKit
import MacMonKit
import ServiceManagement

/// Self-test for agents: runs the app's real sampling on this Mac, prints
/// PASS or FAIL per check, and quits with exit code 0 or 1.
///   ~/Applications/MacMon.app/Contents/MacOS/MacMon --selftest
/// (tools/selftest.sh does this.) Add a check for every story with logic.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(monitor: Monitor) {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        let savedSort = monitor.sortKey
        Task {
            // S-003: the window is open, so every tick samples every process.
            monitor.windowVisible = true
            monitor.sortKey = .cpu
            try? await Task.sleep(for: .seconds(1))
            monitor.tick()
            let apps = monitor.apps
            check("the list shows apps", apps.count > 3, "\(apps.count) apps")
            check("MacMon finds itself as an app", apps.contains { $0.name == "MacMon" })
            check("CPU sort is highest first",
                  zip(apps, apps.dropFirst()).allSatisfy { ($0.cpuPercent ?? -1) >= ($1.cpuPercent ?? -1) })

            // S-008: an open app lists its processes under it.
            if let many = apps.first(where: { $0.processes.count > 1 }) {
                let state = ListState()
                let closed = ListRow.build(apps: apps, memoryTotal: monitor.totals.memoryTotal, state: state, showSystem: true)
                state.expanded = [many.id]
                let open = ListRow.build(apps: apps, memoryTotal: monitor.totals.memoryTotal, state: state, showSystem: true)
                check("opening an app shows its processes", open.count == closed.count + many.processes.count,
                      "\(closed.count) -> \(open.count)")
            }

            // S-009: Finder is a running app MacMon can ask to quit; System is not.
            if let finder = apps.first(where: { $0.bundlePath?.hasSuffix("/Finder.app") == true }) {
                check("Quit finds the running app", AppActions.runningApp(finder) != nil)
            }
            if let system = apps.first(where: \.isSystem) {
                check("System can't be quit", AppActions.runningApp(system) == nil)
            }

            // S-010: Force Quit kills a process at once.
            let sleeper = Process()
            sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
            sleeper.arguments = ["60"]
            if (try? sleeper.run()) != nil {
                let target = AppActions.ForceQuitTarget(name: "sleep", pid: sleeper.processIdentifier, app: nil)
                let problem = AppActions.forceQuit(target)
                sleeper.waitUntilExit()
                check("Force Quit kills a process", problem == nil && sleeper.terminationReason == .uncaughtSignal)
            }
            // launchd (pid 1) belongs to root: a clear message, not silence.
            let refused = AppActions.forceQuit(AppActions.ForceQuitTarget(name: "launchd", pid: 1, app: nil))
            check("Force Quit explains a missing permission", refused == "You don't have permission to quit “launchd”.",
                  refused ?? "nil")

            // S-011: search keeps matching apps, and apps with a matching process.
            let search = ListState()
            search.search = "MacMon"
            let found = ListRow.build(apps: apps, memoryTotal: monitor.totals.memoryTotal, state: search, showSystem: true)
            check("search finds MacMon", found.contains { if case .app(let a) = $0 { a.name == "MacMon" } else { false } })
            search.search = "zz-no-such-app-zz"
            check("search with no match is empty",
                  ListRow.build(apps: apps, memoryTotal: monitor.totals.memoryTotal, state: search, showSystem: true).isEmpty)

            // S-012: hiding system processes drops the System row.
            let hidden = ListRow.build(apps: apps, memoryTotal: monitor.totals.memoryTotal, state: ListState(), showSystem: false)
            check("hiding system processes drops System",
                  !hidden.contains { if case .app(let a) = $0 { a.app.isSystem } else { false } })

            // S-004
            monitor.sortKey = .memory
            let byMemory = monitor.apps
            check("Memory sort is highest first",
                  zip(byMemory, byMemory.dropFirst()).allSatisfy { $0.memory >= $1.memory })
            monitor.sortKey = savedSort

            // S-005
            let t = monitor.totals
            check("totals have CPU", t.cpuPercent.map { (0...100).contains($0) } ?? false)
            check("memory used is below installed memory", t.memoryUsed > 0 && t.memoryUsed <= t.memoryTotal)
            // S-022: after two readings, the System group (WindowServer draws the screen) has GPU.
            monitor.tick()
            check("GPU per app is measured", monitor.apps.contains { $0.gpuPercent != nil },
                  "\(monitor.apps.filter { $0.gpuPercent != nil }.count) apps with GPU")
            // S-021: network in and out, for the whole Mac.
            check("totals have network", (t.networkIn ?? -1) >= 0 && (t.networkOut ?? -1) >= 0)
            // S-020
            check("totals have GPU", t.gpuPercent.map { (0...100).contains($0) } ?? false)

            // S-007: hidden, ticks do no per-process sampling.
            monitor.windowVisible = false
            let before = monitor.processTicks
            monitor.tick(); monitor.menuBarTick(); monitor.menuBarTick()
            check("hidden ticks skip per-process sampling", monitor.processTicks == before)

            // S-013: the open panel samples every process; closed, it stops.
            let panelStart = monitor.processTicks
            StatusItemController.shared.ignoresOutsideClicks = true
            StatusItemController.shared.showPanel()
            try? await Task.sleep(for: .seconds(monitor.interval + 1))
            check("the open panel updates live", StatusItemController.shared.panelShown && monitor.processTicks > panelStart,
                  "shown=\(StatusItemController.shared.panelShown), ticks \(panelStart) -> \(monitor.processTicks) closed by: \(StatusItemController.shared.lastCloseReason)")
            // S-014: the panel's sort is its own and is remembered.
            let savedPanelSort = monitor.panelSortKey, windowSort = monitor.sortKey
            monitor.panelSortKey = savedPanelSort == .cpu ? .memory : .cpu
            check("the panel sort is remembered apart from the window's",
                  UserDefaults.standard.string(forKey: "panelSortKey") == monitor.panelSortKey.rawValue
                    && monitor.sortKey == windowSort)
            monitor.panelSortKey = savedPanelSort
            StatusItemController.shared.togglePanel()
            StatusItemController.shared.ignoresOutsideClicks = false
            try? await Task.sleep(for: .seconds(0.5))
            let panelEnd = monitor.processTicks
            try? await Task.sleep(for: .seconds(monitor.interval + 0.5))
            check("the closed panel stops per-process sampling", !monitor.panelOpen && monitor.processTicks == panelEnd,
                  "\(panelEnd) -> \(monitor.processTicks)")

            // S-006: the menu bar shows CPU and memory.
            let label = StatusItemController.shared.shownText
            check("menu bar shows CPU and memory", label.contains("CPU") && label.contains("Memory"), label)

            // S-015: the graph style keeps the spoken text, and switching back restores numbers.
            let status = StatusItemController.shared
            let savedStyle = status.style
            status.style = .graph
            monitor.menuBarTick()
            check("the menu bar graph keeps its spoken text", status.shownText.contains("CPU"), status.shownText)
            // S-016: each menu bar style applies at once; fewer parts, a narrower item.
            status.style = .numbers
            let fullWidth = status.itemWidth
            status.style = .cpuOnly
            let cpuWidth = status.itemWidth
            status.style = .iconOnly
            let iconWidth = status.itemWidth
            check("menu bar styles apply at once", fullWidth > cpuWidth && cpuWidth > iconWidth && iconWidth > 0,
                  "\(fullWidth) > \(cpuWidth) > \(iconWidth)")
            status.style = savedStyle

            // S-016: the panel's app count is kept; Open at Login shows the system's state.
            let savedCount = monitor.panelCount
            monitor.panelCount = 3
            check("the panel app count is remembered", UserDefaults.standard.integer(forKey: "panelCount") == 3)
            monitor.panelCount = savedCount
            LoginItem.shared.refresh()
            let real = SMAppService.mainApp.status
            check("Open at Login reflects the system", LoginItem.shared.isOn == (real == .enabled || real == .requiresApproval),
                  "status \(real.rawValue)")

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
