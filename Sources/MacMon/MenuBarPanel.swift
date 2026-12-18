import MacMonKit
import SwiftUI

/// The menu bar panel (S-013): the Mac's totals and the top apps, so a
/// glance doesn't need the window. Per-process sampling runs only while it
/// is open (`Monitor.panelOpen`).
struct MenuBarPanel: View {
    static let width: CGFloat = 360

    @Environment(Monitor.self) private var monitor
    var openMain: () -> Void = {}
    var openSettings: () -> Void = {}

    var body: some View {
        @Bindable var monitor = monitor
        VStack(alignment: .leading, spacing: 0) {
            TotalsHeader(totals: monitor.totals, showNetwork: monitor.showNetwork, stacked: true)
            Divider()
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack {
                    Text("Top Apps").font(.headline)
                    Spacer()
                    // S-014: the switch sits above the list it sorts.
                    Picker("Sort top apps by", selection: $monitor.panelSortKey) {
                        Text("CPU").tag(SortKey.cpu)
                        Text("Memory").tag(SortKey.memory)
                        Text("GPU").tag(SortKey.gpu)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                }
                .padding(.horizontal, Space.lg)
                .frame(height: TopAppLine.height)
                TopAppsList(rows: rows, count: monitor.panelCount)
            }
            .padding(.vertical, Space.md)
            Divider()
            HStack {
                Button("Open MacMon", action: openMain)
                    .keyboardShortcut("o")
                Spacer()
                Menu {
                    Button("Settings…", action: openSettings).keyboardShortcut(",")
                    Divider()
                    Button("Quit MacMon") { NSApp.terminate(nil) }.keyboardShortcut("q")
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Settings and Quit")
                .accessibilityLabel("More")
            }
            .padding(Space.lg)
        }
        .frame(width: Self.width)
        .gridArea("panel")
    }

    private var rows: [TopAppRow] {
        let total = monitor.totals.memoryTotal
        return AppGrouping.sorted(monitor.apps.filter { monitor.showSystem || !$0.isSystem }, by: monitor.panelSortKey)
            .prefix(monitor.panelCount)
            .map { app in
                TopAppRow(id: app.id, app: app, name: AppInfo.name(for: app),
                          cpuText: Format.cpu(app.cpuPercent),
                          cpuLoad: app.isSystem ? .normal : LoadLevel.cpu(app.cpuPercent),
                          memoryText: Format.memory(app.memory),
                          memoryLoad: app.isSystem ? .normal : LoadLevel.memory(app.memory, of: total),
                          gpuText: Format.cpu(app.gpuPercent),
                          gpuLoad: LoadLevel.cpu(app.gpuPercent))
            }
    }
}

struct TopAppRow: Identifiable, Equatable {
    let id: String
    let app: AppGroup
    let name: String
    let cpuText: String
    let cpuLoad: LoadLevel
    let memoryText: String
    let memoryLoad: LoadLevel
    let gpuText: String
    let gpuLoad: LoadLevel

    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.name == b.name && a.cpuText == b.cpuText && a.cpuLoad == b.cpuLoad
            && a.memoryText == b.memoryText && a.memoryLoad == b.memoryLoad
            && a.gpuText == b.gpuText && a.gpuLoad == b.gpuLoad
    }
}

private struct TopAppsList: View {
    let rows: [TopAppRow]
    let count: Int

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                TopAppLine(row: row).equatable()
            }
            // Before the first reading: the same height, so the panel doesn't jump.
            ForEach(min(rows.count, count)..<count, id: \.self) { _ in
                Color.clear.frame(height: TopAppLine.height)
            }
        }
        .overlay {
            if rows.isEmpty { ProgressView().controlSize(.small) }
        }
        .transaction { $0.animation = nil }
    }
}

struct TopAppLine: View, Equatable {
    static let height: CGFloat = 24
    let row: TopAppRow

    var body: some View {
        HStack(spacing: Space.sm) {
            Group {
                if let icon = AppInfo.icon(for: row.app) {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "gearshape.2").foregroundStyle(.secondary)
                }
            }
            .frame(width: 16, height: 16)
            Text(row.name)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            number(row.cpuText, load: row.cpuLoad)
            number(row.memoryText, load: row.memoryLoad)
            number(row.gpuText, load: row.gpuLoad)
        }
        .padding(.horizontal, Space.lg)
        .frame(height: Self.height)
        .help(row.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), CPU \(row.cpuText), Memory \(row.memoryText), GPU \(row.gpuText)")
    }

    private func number(_ text: String, load: LoadLevel) -> some View {
        Text(text)
            .monospacedDigit()
            .fontWeight(LoadColor.weight(load))
            .foregroundStyle(load == .normal ? AnyShapeStyle(.secondary) : AnyShapeStyle(LoadColor.of(load)))
            .frame(width: 60, alignment: .trailing)
    }
}
