import MacMonKit
import SwiftUI

/// The main window: Mac totals, then one row per app (S-003, S-004, S-005).
struct ContentView: View {
    @Environment(Monitor.self) private var monitor

    var body: some View {
        VStack(spacing: 0) {
            TotalsHeader(totals: monitor.totals)
            Divider()
            AppTable()
        }
        .windowVisibility { monitor.windowVisible = $0 }
    }
}

// MARK: - Totals (S-005)

struct TotalsHeader: View {
    let totals: SystemTotals

    var body: some View {
        HStack(spacing: Space.section) {
            Total(title: "CPU",
                  value: Format.cpu(totals.cpuPercent),
                  fraction: (totals.cpuPercent ?? 0) / 100,
                  load: LoadLevel.totalCPU(totals.cpuPercent),
                  accessibility: "Total CPU \(Format.cpu(totals.cpuPercent))")
                .gridProbe("cpu", area: "totals", edge: nil)
            Total(title: "Memory",
                  value: "\(Format.gigabytes(totals.memoryUsed)) of \(Format.gigabytes(totals.memoryTotal, digits: 0)) GB",
                  fraction: totals.memoryTotal == 0 ? 0 : Double(totals.memoryUsed) / Double(totals.memoryTotal),
                  load: LoadLevel(totals.pressure),
                  note: totals.pressure == .normal ? nil : "Memory pressure: \(pressureName)",
                  accessibility: "Memory \(Format.gigabytes(totals.memoryUsed)) of \(Format.gigabytes(totals.memoryTotal, digits: 0)) gigabytes used, pressure \(pressureName.lowercased())")
                .help("Memory pressure: \(pressureName)")
                .gridProbe("memory", area: "totals", edge: nil)
        }
        .padding(.horizontal, Space.margin)
        .padding(.vertical, Space.lg)
        .gridArea("totals")
    }

    private var pressureName: String {
        switch totals.pressure {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }

}

private struct Total: View {
    let title: String
    let value: String
    let fraction: Double
    let load: LoadLevel
    var note: String?
    let accessibility: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(title).font(.headline)
                Text(value)
                    .font(.body.monospacedDigit().weight(LoadColor.weight(load)))
                    .foregroundStyle(load == .normal ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                if let note {
                    Text(note).font(.callout.weight(.semibold)).foregroundStyle(LoadColor.of(load))
                }
            }
            Meter(fraction: fraction, tint: LoadColor.of(load), height: 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
    }
}

// MARK: - App list (S-003, S-004)

/// One row per app. A plain stack of fixed-height rows instead of a Table:
/// a Table reworks its NSTableView on every refresh, which cost MacMon
/// about 3 % CPU. This draws only the rows on screen and nothing else.
struct AppTable: View {
    @Environment(Monitor.self) private var monitor
    static let rowHeight: CGFloat = 28
    static let numberColumn: CGFloat = 140

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        AppRow(row: row).equatable()
                    }
                }
            }
            .overlay {
                // Only while visible: a spinner animates even in a hidden window.
                if monitor.apps.isEmpty, monitor.windowVisible { ProgressView().controlSize(.small) }
            }
        }
        .transaction { $0.animation = nil }
    }

    /// What each row shows, rounded to what can be seen. A row whose text and
    /// bars look the same as last time is equal, and SwiftUI skips it.
    private var rows: [AppRowModel] {
        let total = monitor.totals.memoryTotal
        return monitor.apps.enumerated().map { index, app in
            AppRowModel(
                id: app.id, app: app, name: AppInfo.name(for: app),
                processCount: app.processes.count,
                cpuText: Format.cpu(app.cpuPercent),
                cpuBar: Meter.points((app.cpuPercent ?? 0) / 100),
                cpuLoad: app.isSystem ? .normal : LoadLevel.cpu(app.cpuPercent),
                memoryText: Format.memory(app.memory),
                memoryBar: Meter.points(total == 0 ? 0 : Double(app.memory) / Double(total)),
                memoryLoad: app.isSystem ? .normal : LoadLevel.memory(app.memory, of: total),
                striped: !index.isMultiple(of: 2))
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("App")
                .frame(maxWidth: .infinity, alignment: .leading)
            SortHeader(title: "CPU", key: .cpu, shortcut: "⌘1")
                .frame(width: Self.numberColumn, alignment: .leading)
            SortHeader(title: "Memory", key: .memory, shortcut: "⌘2")
                .frame(width: Self.numberColumn, alignment: .leading)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.margin)
        .frame(height: 28)
    }
}

/// A column header that sorts the list by its column, highest first (S-004).
private struct SortHeader: View {
    @Environment(Monitor.self) private var monitor
    let title: String
    let key: SortKey
    let shortcut: String
    @State private var hovering = false

    var body: some View {
        let active = monitor.sortKey == key
        Button {
            monitor.sortKey = key
        } label: {
            HStack(spacing: Space.xs) {
                Text(title)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    // Hover shows where a click would sort; never shifts the layout.
                    .opacity(active ? 1 : hovering ? 0.5 : 0)
            }
            .frame(width: 72, alignment: .trailing)
            .foregroundStyle(active ? Palette.accentText : hovering ? .primary : .secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Sort by \(title), highest first (\(shortcut))")
        .accessibilityLabel(active ? "\(title), sorted, highest first" : title)
    }
}

struct AppRowModel: Identifiable, Equatable {
    let id: String
    let app: AppGroup
    let name: String
    let processCount: Int
    let cpuText: String
    let cpuBar: CGFloat
    let cpuLoad: LoadLevel
    let memoryText: String
    let memoryBar: CGFloat
    let memoryLoad: LoadLevel
    let striped: Bool

    /// Only what is drawn; the samples inside `app` change every tick.
    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.name == b.name && a.processCount == b.processCount
            && a.cpuText == b.cpuText && a.cpuBar == b.cpuBar
            && a.cpuLoad == b.cpuLoad && a.memoryLoad == b.memoryLoad
            && a.memoryText == b.memoryText && a.memoryBar == b.memoryBar && a.striped == b.striped
    }
}

private struct AppRow: View, Equatable {
    let row: AppRowModel

    var body: some View {
        HStack(spacing: 0) {
            AppNameCell(row: row)
                .frame(maxWidth: .infinity, alignment: .leading)
            NumberCell(text: row.cpuText, bar: row.cpuBar, load: row.cpuLoad)
                .help(row.app.isSystem ? "Includes processes MacMon can't read without admin rights." : "")
            NumberCell(text: row.memoryText, bar: row.memoryBar, load: row.memoryLoad)
        }
        .padding(.horizontal, Space.margin)
        .frame(height: AppTable.rowHeight)
        .background(row.striped ? Surface.stripe : Color.clear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), CPU \(row.cpuText), Memory \(row.memoryText)")
    }
}

private struct AppNameCell: View {
    let row: AppRowModel

    var body: some View {
        HStack(spacing: Space.sm) {
            Group {
                if let icon = AppInfo.icon(for: row.app) {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "gearshape.2").foregroundStyle(.secondary)
                }
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
            Text(row.name)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(row.name)
            if row.processCount > 1 {
                Text("\(row.processCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .help("\(row.processCount) processes")
            }
        }
    }
}

/// A number and its bar, in one fixed-width column.
private struct NumberCell: View {
    let text: String
    let bar: CGFloat
    var load: LoadLevel = .normal

    var body: some View {
        HStack(spacing: Space.sm) {
            Text(text)
                .font(.body.monospacedDigit().weight(LoadColor.weight(load)))
                .frame(width: 72, alignment: .trailing)
            Meter(filled: bar, tint: LoadColor.of(load), height: 4, width: Meter.rowWidth)
                .accessibilityHidden(true)
        }
        .frame(width: AppTable.numberColumn, alignment: .leading)
    }
}

/// A thin bar: a track with a filled part. Decorative; the number next to it
/// carries the meaning. Give `width` when it is known (list rows): then no
/// GeometryReader is needed.
struct Meter: View {
    static let rowWidth: CGFloat = 40

    var fraction: Double = 0
    /// Filled points for a fixed-width bar (list rows), from `Meter.points`.
    var filled: CGFloat?
    let tint: Color
    var height: CGFloat = 4
    var width: CGFloat?

    init(fraction: Double, tint: Color, height: CGFloat = 4) {
        self.fraction = fraction
        self.tint = tint
        self.height = height
    }

    init(filled: CGFloat, tint: Color, height: CGFloat, width: CGFloat) {
        self.filled = filled
        self.tint = tint
        self.height = height
        self.width = width
    }

    /// The filled length of a row bar, rounded to whole points, at least a dot when above zero.
    static func points(_ fraction: Double, width: CGFloat = rowWidth, height: CGFloat = 4) -> CGFloat {
        guard fraction > 0 else { return 0 }
        return max(height, (width * min(1, fraction)).rounded())
    }

    var body: some View {
        if let width, let filled {
            bar(width, filled: filled)
        } else {
            GeometryReader { geo in
                bar(geo.size.width, filled: Self.points(fraction, width: geo.size.width, height: height))
            }
            .frame(height: height)
        }
    }

    private func bar(_ width: CGFloat, filled: CGFloat) -> some View {
        Capsule().fill(.quaternary)
            .frame(width: width, height: height)
            .overlay(alignment: .leading) {
                Capsule().fill(tint).frame(width: filled)
            }
    }
}

// MARK: - Window visibility (S-007)

extension View {
    /// Reports whether the window is on screen: false when closed, minimized,
    /// on another Space, or fully covered. Sampling stops while it is false.
    func windowVisibility(_ action: @escaping (Bool) -> Void) -> some View {
        background(VisibilityHook(action: action))
            .onDisappear { action(false) }
    }
}

private struct VisibilityHook: NSViewRepresentable {
    let action: (Bool) -> Void

    func makeNSView(context: Context) -> NSView { Probe(action: action) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Probe: NSView {
        let action: (Bool) -> Void
        private var token: NSObjectProtocol?

        init(action: @escaping (Bool) -> Void) {
            self.action = action
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            guard let window else { return }
            token = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.report() }
            }
            report()
        }

        private func report() {
            guard let window else { return }
            action(window.isVisible && window.occlusionState.contains(.visible))
        }
    }
}
