import Darwin
import Testing
@testable import MacMonKit

// MARK: - S-002 grouping

@Test("Outermost app bundle", arguments: [
    ("/Applications/Safari.app/Contents/MacOS/Safari", "/Applications/Safari.app"),
    ("/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)",
     "/Applications/Google Chrome.app"),
    ("/usr/sbin/cfprefsd", nil),
    ("", nil),
])
func outermostBundle(_ path: String, expected: String?) {
    #expect(AppGrouping.bundlePath(for: path) == expected)
}

private func p(_ pid: Int32, parent: Int32 = 1, responsible: Int32? = nil, _ path: String,
               cpu: Double? = 1, mem: UInt64 = 100) -> ProcessSample {
    ProcessSample(pid: pid, parentPID: parent, responsiblePID: responsible ?? pid,
                  name: String(path.split(separator: "/").last ?? ""), path: path,
                  cpuPercent: cpu, memory: mem)
}

@Test func groupsHelpersResponsibleAndChildren() {
    let samples = [
        p(10, "/Applications/Safari.app/Contents/MacOS/Safari", cpu: 5, mem: 500),
        // Web content: no .app in its path, but Safari is responsible.
        p(11, responsible: 10, "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent", cpu: 20, mem: 1_000),
        p(20, "/Applications/Xcode.app/Contents/MacOS/Xcode", cpu: 2, mem: 300),
        // A command line child of Xcode.
        p(21, parent: 20, "/usr/bin/clang", cpu: 50, mem: 200),
        p(30, "/usr/sbin/cfprefsd", cpu: nil, mem: 10),
        // An app started from Terminal is still its own app.
        p(40, responsible: 50, "/Applications/Notes.app/Contents/MacOS/Notes", cpu: 0, mem: 50),
        p(50, "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal", cpu: 0, mem: 50),
    ]
    let groups = AppGrouping.group(samples, sortedBy: .cpu)
    #expect(groups.map(\.name) == ["Xcode", "Safari", "Notes", "Terminal", "System"])
    #expect(groups[0].cpuPercent == 52)
    #expect(groups[0].memory == 500)
    #expect(groups[1].processes.map(\.pid) == [11, 10])
    #expect(groups[4].isSystem && groups[4].cpuPercent == nil)

    let byMemory = AppGrouping.group(samples, sortedBy: .memory)
    #expect(byMemory.map(\.name) == ["Safari", "Xcode", "Notes", "Terminal", "System"])
}

// MARK: - S-001 sampler on the real system

@Test func samplerSeesThisProcess() throws {
    let sampler = ProcessSampler()
    let me = getpid()
    let first = sampler.sample()
    let firstMe = try #require(first.first { $0.pid == me })
    #expect(firstMe.cpuPercent == nil, "first tick has no CPU yet")
    #expect(firstMe.memory > 1_000_000)
    #expect(first.count > 50)

    // Burn a little CPU so the second tick has something to see.
    var x = 0.0
    for i in 0..<3_000_000 { x += sin(Double(i)) }
    #expect(x != 0.123)

    let second = sampler.sample()
    let secondMe = try #require(second.first { $0.pid == me })
    let cpu = try #require(secondMe.cpuPercent)
    #expect(cpu > 0 && cpu <= 100)
}

@Test func samplerReadsMostProcessesAndStaysBounded() {
    let sampler = ProcessSampler()
    for _ in 0..<50 { _ = sampler.sample() }
    let samples = sampler.sample()
    // Root processes may be unreadable for a normal user; report how many.
    print("read \(samples.count) processes, \(sampler.unreadableCount) unreadable")
    #expect(samples.count > 50)
    #expect(samples.allSatisfy { ($0.cpuPercent ?? 0) <= 100 })
}

@Test func systemTotals() {
    let s = SystemSampler()
    let first = s.sample()
    #expect(first.cpuPercent == nil)
    #expect(first.memoryTotal > 1 << 30)
    #expect(first.memoryUsed > 0 && first.memoryUsed <= first.memoryTotal)
    // The kernel adds CPU ticks up in batches of up to ~0.6 s.
    usleep(1_000_000)
    let cpu = s.cpuPercent()
    #expect(cpu != nil && cpu! >= 0 && cpu! <= 100)
}

// MARK: - S-017 load levels

@Test func loadLevels() {
    #expect(LoadLevel.cpu(nil) == .normal)
    #expect(LoadLevel.cpu(24.9) == .normal)
    #expect(LoadLevel.cpu(25) == .high)
    #expect(LoadLevel.cpu(50) == .critical)
    let gb: UInt64 = 1 << 30
    #expect(LoadLevel.memory(3 * gb, of: 32 * gb) == .normal)
    #expect(LoadLevel.memory(4 * gb, of: 32 * gb) == .high)
    #expect(LoadLevel.memory(7 * gb, of: 32 * gb) == .critical)
    #expect(LoadLevel.memory(1, of: 0) == .normal)
    #expect(LoadLevel(MemoryPressure.warning) == .high)
    #expect(LoadLevel.totalCPU(61) == .normal)
    #expect(LoadLevel.totalCPU(75) == .high)
    #expect(LoadLevel.totalCPU(95) == .critical)
}

// MARK: - S-015 menu bar graph history

@Test func ringBufferKeepsTheLastValuesWithoutAllocating() {
    var ring = RingBuffer(capacity: 30)
    #expect(ring.count == 0)
    ring.append(1); ring.append(2)
    #expect(ring.values == [1, 2])
    var copyCheck = ring
    copyCheck.append(0)  // a copy may allocate once; the original keeps its storage
    let address = ring.storageAddress
    for i in 3...35 { ring.append(Double(i)) }
    #expect(ring.count == 30)
    #expect(ring[0] == 6)
    #expect(ring[29] == 35)
    #expect(ring.values == (6...35).map(Double.init))
    #expect(ring.storageAddress == address)
}

// MARK: - S-020, S-022 GPU

@Test func gpuCreatorNames() {
    #expect(GPUSampler.pid(fromCreator: "pid 409, WindowServer") == 409)
    #expect(GPUSampler.pid(fromCreator: "pid 1, launchd") == 1)
    #expect(GPUSampler.pid(fromCreator: "kernel") == nil)
}

@Test func gpuUtilizationAndPerProcess() {
    let gpu = GPUSampler()
    if let use = gpu.utilization() {
        #expect((0...100).contains(use))
    }
    #expect(gpu.perProcess().isEmpty)  // the first call has nothing to compare with
    usleep(500_000)
    let shares = gpu.perProcess()
    #expect(shares.values.allSatisfy { (0...100).contains($0) })
    // WindowServer draws the screen, so it has a GPU client on any Mac with a display.
    #expect(!gpu.gpuTimes().isEmpty)
}

@Test func gpuSumsPerAppAndSorts() {
    func p(_ pid: Int32, _ path: String, gpu: Double?, responsible: Int32? = nil) -> ProcessSample {
        ProcessSample(pid: pid, parentPID: 1, responsiblePID: responsible ?? pid, name: "p\(pid)", path: path,
                      cpuPercent: 1, memory: 1, gpuPercent: gpu)
    }
    let web = "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.GPU.xpc/Contents/MacOS/GPU"
    let groups = AppGrouping.group([
        p(10, "/Applications/Safari.app/Contents/MacOS/Safari", gpu: 2),
        p(11, web, gpu: 9, responsible: 10),
        p(20, "/Applications/Notes.app/Contents/MacOS/Notes", gpu: nil),
        p(30, "/Applications/Game.app/Contents/MacOS/Game", gpu: 40),
    ], sortedBy: .gpu)
    #expect(groups.map(\.name) == ["Game", "Safari", "Notes"])
    #expect(groups[1].gpuPercent == 11)
    #expect(groups[2].gpuPercent == nil)
    #expect(groups[1].processes.first?.pid == 11)
}

// MARK: - S-021 network

@Test func networkCountersWrapAndRates() {
    #expect(NetworkSampler.delta(10, 25) == 15)
    #expect(NetworkSampler.delta(UInt32.max - 4, 5) == 10)  // wrapped at 4 GB
    let net = NetworkSampler()
    #expect(net.rates() == nil)
    usleep(300_000)
    let rates = net.rates()
    #expect(rates != nil)
    #expect((rates?.in ?? -1) >= 0 && (rates?.out ?? -1) >= 0)
}

// MARK: - S-008, S-011, S-012, S-013 list rules

private func listApps() -> [AppGroup] {
    func p(_ pid: Int32, _ path: String, cpu: Double, responsible: Int32? = nil) -> ProcessSample {
        ProcessSample(pid: pid, parentPID: 1, responsiblePID: responsible ?? pid,
                      name: String(path.split(separator: "/").last ?? ""), path: path, cpuPercent: cpu, memory: 1)
    }
    return AppGrouping.group([
        p(1, "/Applications/Safari.app/Contents/MacOS/Safari", cpu: 3),
        p(2, "/System/Library/WebKit.framework/XPCServices/WebContent", cpu: 9, responsible: 1),
        p(3, "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal", cpu: 1),
        p(4, "/opt/homebrew/bin/node", cpu: 5, responsible: 3),
        p(5, "/usr/sbin/cfprefsd", cpu: 2),
    ])
}

@Test func listShowsOpenAppsWithTheirProcesses() {
    let apps = listApps()
    let closed = ListRules.visible(apps, query: ListQuery(), name: \.name)
    #expect(closed.map(\.name) == ["Safari", "Terminal", "System"])
    #expect(closed.allSatisfy { $0.processes.isEmpty && !$0.open })
    let open = ListRules.visible(apps, query: ListQuery(expanded: ["/Applications/Safari.app"]), name: \.name)
    #expect(open[0].open && open[0].processes.count == 2)
    // One process only: no chevron and no process rows, even when asked.
    let single = ListRules.visible(apps, query: ListQuery(expanded: [AppGroup.systemID]), name: \.name)
    #expect(single[2].processes.isEmpty && !single[2].open)
}

@Test func searchKeepsAppsWithMatchingProcesses() {
    let apps = listApps()
    let byApp = ListRules.visible(apps, query: ListQuery(search: "saf"), name: \.name)
    #expect(byApp.map(\.name) == ["Safari"] && byApp[0].processes.isEmpty)
    let byProcess = ListRules.visible(apps, query: ListQuery(search: " node "), name: \.name)
    #expect(byProcess.map(\.name) == ["Terminal"])
    #expect(byProcess[0].processes.map(\.pid) == [4])
    #expect(ListRules.visible(apps, query: ListQuery(search: "Photoshop"), name: \.name).isEmpty)
}

@Test func systemCanBeHiddenAndTopAppsFollow() {
    let apps = listApps()
    #expect(!ListRules.visible(apps, query: ListQuery(showSystem: false), name: \.name).contains { $0.app.isSystem })
    #expect(ListRules.top(apps, by: .cpu, count: 2, showSystem: true).map(\.name) == ["Safari", "Terminal"])
    #expect(ListRules.top(apps, by: .cpu, count: 5, showSystem: false).count == 2)
}

// MARK: - Metrics

@Test func metricsValuesBarsAndLoads() {
    let gb: UInt64 = 1 << 30
    let app = AppGroup(id: "/Applications/X.app", name: "X", bundlePath: "/Applications/X.app",
                       cpuPercent: 30, memory: 4 * gb, gpuPercent: nil, processes: [])
    #expect(SortKey.cpu.value(of: app) == 30)
    #expect(SortKey.memory.value(of: app) == Double(4 * gb))
    #expect(SortKey.gpu.value(of: app) == nil)
    #expect(SortKey.cpu.fraction(30, memoryTotal: 0) == 0.3)
    #expect(SortKey.memory.fraction(Double(4 * gb), memoryTotal: 16 * gb) == 0.25)
    #expect(SortKey.gpu.fraction(nil, memoryTotal: 16 * gb) == 0)
    #expect(SortKey.cpu.load(of: app, memoryTotal: 16 * gb) == .high)
    #expect(SortKey.memory.load(of: app, memoryTotal: 16 * gb) == .critical)
    var system = app
    system.id = AppGroup.systemID
    #expect(SortKey.cpu.load(of: system, memoryTotal: 16 * gb) == .normal)
}
